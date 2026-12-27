------------------------------------------------------------------------------
--  NakedWasm Engine Body — Pure SPARK Core 1.0 Decoder & Interpreter       --
--  License: Apache-2.0 | 100% SPARK_Mode => On                             --
--                                                                          --
--  No recursion, no heap, no POSIX, no libc, strict bounds & fuel metering.--
------------------------------------------------------------------------------
pragma SPARK_Mode (On);

package body NakedWasm_Engine
  with SPARK_Mode => On
is
   procedure Read_U32_LEB
     (Buf    : Byte_Array;
      Pos    : in out Positive;
      Limit  : Positive;
      Val    : out Unsigned_32;
      Status : out Status_Code)
   with
     Global => null,
     Pre    => Buf'First = 1 and then Limit <= Buf'Last and then Pos <= Limit + 1
   is
      Shift : Natural := 0;
      B     : Unsigned_8;
   begin
      Val := 0;
      for Step in 1 .. 5 loop
         if Pos > Limit then
            Status := Status_Malformed_Module;
            return;
         end if;
         B   := Buf (Pos);
         Pos := Pos + 1;
         if Shift = 28 and then (B and 16#F0#) /= 0 then
            Status := Status_Malformed_Module;
            return;
         end if;
         Val := Val or Shift_Left (Unsigned_32 (B and 16#7F#), Shift);
         if (B and 16#80#) = 0 then
            Status := Status_OK;
            return;
         end if;
         Shift := Shift + 7;
      end loop;
      Status := Status_Malformed_Module;
   end Read_U32_LEB;

   procedure Read_I32_LEB
     (Buf    : Byte_Array;
      Pos    : in out Positive;
      Limit  : Positive;
      Val    : out Unsigned_32;
      Status : out Status_Code)
   with
     Global => null,
     Pre    => Buf'First = 1 and then Limit <= Buf'Last and then Pos <= Limit + 1
   is
      Shift : Natural := 0;
      B     : Unsigned_8 := 0;
   begin
      Val := 0;
      for Step in 1 .. 5 loop
         if Pos > Limit then
            Status := Status_Malformed_Module;
            return;
         end if;
         B   := Buf (Pos);
         Pos := Pos + 1;
         Val := Val or Shift_Left (Unsigned_32 (B and 16#7F#), Shift);
         Shift := Shift + 7;
         if (B and 16#80#) = 0 then
            if Shift < 32 and then (B and 16#40#) /= 0 then
               Val := Val or Shift_Left (Unsigned_32'(16#FFFF_FFFF#), Shift);
            end if;
            Status := Status_OK;
            return;
         end if;
      end loop;
      Status := Status_Malformed_Module;
   end Read_I32_LEB;

   procedure Reset_Module (M : in out Module) is
   begin
      M.Valid        := False;
      M.Raw_Len      := 0;
      M.Type_Count   := 0;
      M.Func_Count   := 0;
      M.Export_Count := 0;
      M.Global_Count := 0;
      M.Has_Memory   := False;
      M.Mem_Size     := 0;
      for I in 0 .. Max_Funcs - 1 loop
         M.Funcs (I).Defined    := False;
         M.Funcs (I).Type_Idx   := 0;
         M.Funcs (I).Local_Cnt  := 0;
         M.Funcs (I).Code_Start := 0;
         M.Funcs (I).Code_End   := 0;
      end loop;
      for I in 0 .. Max_Exports - 1 loop
         M.Exports (I).Used     := False;
         M.Exports (I).Kind     := 0;
         M.Exports (I).Index    := 0;
         M.Exports (I).Name_Len := 0;
      end loop;
   end Reset_Module;

   procedure Decode_And_Validate
     (Bytes  : Byte_Array;
      M      : in out Module;
      Status : out Status_Code)
   is
      Pos      : Positive := 1;
      Sec_ID   : Unsigned_8;
      Sec_Size : Unsigned_32;
      Sec_End  : Natural;
      St       : Status_Code;
   begin
      Reset_Module (M);
      if Bytes'Length < 8 then
         Status := Status_Malformed_Module;
         return;
      end if;

      M.Raw_Len := Bytes'Length;
      for I in 1 .. Bytes'Length loop
         M.Raw (I) := Bytes (Bytes'First + I - 1);
      end loop;

      --  Check magic "\0asm" and version 1 (little-endian)
      if M.Raw (1) /= Wasm_Magic_0 or else M.Raw (2) /= Wasm_Magic_1
        or else M.Raw (3) /= Wasm_Magic_2 or else M.Raw (4) /= Wasm_Magic_3
        or else M.Raw (5) /= 1 or else M.Raw (6) /= 0
        or else M.Raw (7) /= 0 or else M.Raw (8) /= 0
      then
         Status := Status_Malformed_Module;
         return;
      end if;

      Pos := 9;
      while Pos <= M.Raw_Len loop
         Sec_ID := M.Raw (Pos);
         Pos    := Pos + 1;
         Read_U32_LEB (M.Raw, Pos, M.Raw_Len, Sec_Size, St);
         if St /= Status_OK
           or else Sec_Size > Unsigned_32 (M.Raw_Len)
           or else Natural (Sec_Size) > M.Raw_Len - (Pos - 1)
         then
            Status := Status_Malformed_Module;
            return;
         end if;
         Sec_End := Pos + Natural (Sec_Size) - 1;

         case Sec_ID is
            when Sec_Custom =>
               null; -- skip custom sections cleanly

            when Sec_Type =>
               declare
                  Cnt  : Unsigned_32;
                  Form : Unsigned_8;
                  PCnt : Unsigned_32;
                  RCnt : Unsigned_32;
                  VT   : Unsigned_8;
               begin
                  Read_U32_LEB (M.Raw, Pos, Sec_End, Cnt, St);
                  if St /= Status_OK or else Cnt > Unsigned_32 (Max_Types) then
                     Status := Status_Unsupported_Feature;
                     return;
                  end if;
                  M.Type_Count := Natural (Cnt);
                  for T in 0 .. Natural (Cnt) - 1 loop
                     if Pos > Sec_End then
                        Status := Status_Malformed_Module;
                        return;
                     end if;
                     Form := M.Raw (Pos);
                     Pos  := Pos + 1;
                     if Form /= 16#60# then
                        Status := Status_Malformed_Module;
                        return;
                     end if;
                     Read_U32_LEB (M.Raw, Pos, Sec_End, PCnt, St);
                     if St /= Status_OK or else PCnt > Unsigned_32 (Max_Params) then
                        Status := Status_Unsupported_Feature;
                        return;
                     end if;
                     M.Types (T).Param_Count := Natural (PCnt);
                     for P in 1 .. Natural (PCnt) loop
                        if Pos > Sec_End then
                           Status := Status_Malformed_Module;
                           return;
                        end if;
                        VT  := M.Raw (Pos);
                        Pos := Pos + 1;
                        if VT /= Val_I32 and then VT /= Val_I64 then
                           Status := Status_Unsupported_Feature;
                           return;
                        end if;
                        M.Types (T).Params := (if VT = Val_I32 then Kind_I32 else Kind_I64);
                     end loop;
                     Read_U32_LEB (M.Raw, Pos, Sec_End, RCnt, St);
                     if St /= Status_OK or else RCnt > 1 then
                        Status := Status_Unsupported_Feature;
                        return;
                     end if;
                     M.Types (T).Result_Count := Natural (RCnt);
                     if RCnt = 1 then
                        if Pos > Sec_End then
                           Status := Status_Malformed_Module;
                           return;
                        end if;
                        VT  := M.Raw (Pos);
                        Pos := Pos + 1;
                        if VT /= Val_I32 and then VT /= Val_I64 then
                           Status := Status_Unsupported_Feature;
                           return;
                        end if;
                        M.Types (T).Result_Kind := (if VT = Val_I32 then Kind_I32 else Kind_I64);
                     end if;
                  end loop;
               end;

            when Sec_Function =>
               declare
                  Cnt  : Unsigned_32;
                  TIdx : Unsigned_32;
               begin
                  Read_U32_LEB (M.Raw, Pos, Sec_End, Cnt, St);
                  if St /= Status_OK or else Cnt > Unsigned_32 (Max_Funcs) then
                     Status := Status_Unsupported_Feature;
                     return;
                  end if;
                  M.Func_Count := Natural (Cnt);
                  for F in 0 .. Natural (Cnt) - 1 loop
                     Read_U32_LEB (M.Raw, Pos, Sec_End, TIdx, St);
                     if St /= Status_OK or else TIdx >= Unsigned_32 (M.Type_Count) then
                        Status := Status_Validation_Error;
                        return;
                     end if;
                     M.Funcs (F).Defined  := True;
                     M.Funcs (F).Type_Idx := Natural (TIdx);
                  end loop;
               end;

            when Sec_Memory =>
               declare
                  Cnt   : Unsigned_32;
                  Flags : Unsigned_8;
                  Min_P : Unsigned_32;
                  Max_P : Unsigned_32;
               begin
                  Read_U32_LEB (M.Raw, Pos, Sec_End, Cnt, St);
                  if St /= Status_OK or else Cnt > 1 then
                     Status := Status_Unsupported_Feature;
                     return;
                  end if;
                  if Cnt = 1 then
                     if Pos > Sec_End then
                        Status := Status_Malformed_Module;
                        return;
                     end if;
                     Flags := M.Raw (Pos);
                     Pos   := Pos + 1;
                     Read_U32_LEB (M.Raw, Pos, Sec_End, Min_P, St);
                     if St /= Status_OK or else Min_P > 1 then
                        Status := Status_Unsupported_Feature; -- capped at 1 page (64 KiB)
                        return;
                     end if;
                     if (Flags and 1) /= 0 then
                        Read_U32_LEB (M.Raw, Pos, Sec_End, Max_P, St);
                        if St /= Status_OK or else Max_P < Min_P then
                           Status := Status_Malformed_Module;
                           return;
                        end if;
                     end if;
                     M.Has_Memory := True;
                     M.Mem_Size   := Natural (Min_P) * 65_536;
                  end if;
               end;

            when Sec_Export =>
               declare
                  Cnt   : Unsigned_32;
                  NLen  : Unsigned_32;
                  EKind : Unsigned_8;
                  EIdx  : Unsigned_32;
               begin
                  Read_U32_LEB (M.Raw, Pos, Sec_End, Cnt, St);
                  if St /= Status_OK or else Cnt > Unsigned_32 (Max_Exports) then
                     Status := Status_Unsupported_Feature;
                     return;
                  end if;
                  M.Export_Count := Natural (Cnt);
                  for E in 0 .. Natural (Cnt) - 1 loop
                     Read_U32_LEB (M.Raw, Pos, Sec_End, NLen, St);
                     if St /= Status_OK or else NLen > Unsigned_32 (Max_Name_Len)
                       or else Natural (NLen) > Sec_End - (Pos - 1)
                     then
                        Status := Status_Malformed_Module;
                        return;
                     end if;
                     M.Exports (E).Used     := True;
                     M.Exports (E).Name_Len := Natural (NLen);
                     for K in 1 .. Natural (NLen) loop
                        M.Exports (E).Name (K) := M.Raw (Pos);
                        Pos := Pos + 1;
                     end loop;
                     if Pos > Sec_End then
                        Status := Status_Malformed_Module;
                        return;
                     end if;
                     EKind := M.Raw (Pos);
                     Pos   := Pos + 1;
                     Read_U32_LEB (M.Raw, Pos, Sec_End, EIdx, St);
                     if St /= Status_OK or else EIdx >= Unsigned_32 (Max_Funcs) then
                        Status := Status_Validation_Error;
                        return;
                     end if;
                     if EKind = 0 and then EIdx >= Unsigned_32 (M.Func_Count) then
                        Status := Status_Validation_Error;
                        return;
                     end if;
                     M.Exports (E).Kind  := EKind;
                     M.Exports (E).Index := Natural (EIdx);
                  end loop;
               end;

            when Sec_Code =>
               declare
                  Cnt      : Unsigned_32;
                  Body_Sz  : Unsigned_32;
                  Body_End : Natural;
                  L_Groups : Unsigned_32;
                  L_Cnt    : Unsigned_32;
                  Tot_Loc  : Natural;
               begin
                  Read_U32_LEB (M.Raw, Pos, Sec_End, Cnt, St);
                  if St /= Status_OK or else Natural (Cnt) /= M.Func_Count then
                     Status := Status_Validation_Error;
                     return;
                  end if;
                  for F in 0 .. Natural (Cnt) - 1 loop
                     Read_U32_LEB (M.Raw, Pos, Sec_End, Body_Sz, St);
                     if St /= Status_OK or else Body_Sz = 0
                       or else Natural (Body_Sz) > Sec_End - (Pos - 1)
                     then
                        Status := Status_Malformed_Module;
                        return;
                     end if;
                     Body_End := Pos + Natural (Body_Sz) - 1;
                     Read_U32_LEB (M.Raw, Pos, Body_End, L_Groups, St);
                     if St /= Status_OK then
                        Status := Status_Malformed_Module;
                        return;
                     end if;
                     Tot_Loc := M.Types (M.Funcs (F).Type_Idx).Param_Count;
                     for G in 1 .. Natural (L_Groups) loop
                        Read_U32_LEB (M.Raw, Pos, Body_End, L_Cnt, St);
                        if St /= Status_OK or else Pos > Body_End
                          or else L_Cnt > Unsigned_32 (Max_Locals)
                          or else Tot_Loc > Max_Locals - Natural (L_Cnt)
                        then
                           Status := Status_Unsupported_Feature;
                           return;
                        end if;
                        Pos     := Pos + 1; -- skip valtype byte
                        Tot_Loc := Tot_Loc + Natural (L_Cnt);
                     end loop;
                     if Pos > Body_End or else M.Raw (Body_End) /= Op_End then
                        Status := Status_Malformed_Module;
                        return;
                     end if;
                     M.Funcs (F).Local_Cnt  := Tot_Loc;
                     M.Funcs (F).Code_Start := Pos;
                     M.Funcs (F).Code_End   := Body_End;
                     Pos := Body_End + 1;
                  end loop;
               end;

            when others =>
               null; -- skip unsupported optional sections only if validated later
         end case;

         if Sec_End = M.Raw_Len then
            exit;
         end if;
         Pos := Sec_End + 1;
      end loop;

      M.Valid := True;
      Status  := Status_OK;
   end Decode_And_Validate;

   procedure Instantiate
     (M          : Module;
      Inst       : in out Instance;
      Fuel_Limit : Unsigned_64;
      Caps       : Unsigned_64;
      Status     : out Status_Code)
   is
   begin
      Inst.Active     := True;
      Inst.Fuel       := Fuel_Limit;
      Inst.Fuel_Limit := Fuel_Limit;
      Inst.Caps       := Caps;
      Inst.Mod_Ref    := M;
      Inst.Mem_Bytes  := M.Mem_Size;
      Inst.Op_Top     := 0;
      Inst.Call_Top   := 0;
      Inst.Ctrl_Top   := 0;
      for I in 0 .. Max_Linear_Memory - 1 loop
         Inst.Mem (I) := 0;
      end loop;
      Status := Status_OK;
   end Instantiate;

   procedure Find_Export_Func
     (Inst   : Instance;
      Name   : String;
      Idx    : out Natural;
      Status : out Status_Code)
   is
      Same : Boolean;
   begin
      Idx := 0;
      if not Inst.Active or else not Inst.Mod_Ref.Valid then
         Status := Status_Validation_Error;
         return;
      end if;
      for E in 0 .. Inst.Mod_Ref.Export_Count - 1 loop
         if Inst.Mod_Ref.Exports (E).Used
           and then Inst.Mod_Ref.Exports (E).Kind = 0
           and then Inst.Mod_Ref.Exports (E).Name_Len = Name'Length
         then
            Same := True;
            for K in 1 .. Name'Length loop
               if Inst.Mod_Ref.Exports (E).Name (K) /= Character'Pos (Name (Name'First + K - 1)) then
                  Same := False;
               end if;
            end loop;
            if Same then
               Idx    := Inst.Mod_Ref.Exports (E).Index;
               Status := Status_OK;
               return;
            end if;
         end if;
      end loop;
      Status := Status_Export_Not_Found;
   end Find_Export_Func;

   procedure Mem_Load_I32
     (Inst   : Instance;
      Addr   : Natural;
      Val    : out Unsigned_32;
      Status : out Status_Code)
   is
   begin
      Val := 0;
      if not Inst.Active or else Inst.Mem_Bytes < 4 or else Addr > Inst.Mem_Bytes - 4 then
         Status := Status_Mem_Out_Of_Bounds;
         return;
      end if;
      Val := Unsigned_32 (Inst.Mem (Addr))
             or Shift_Left (Unsigned_32 (Inst.Mem (Addr + 1)), 8)
             or Shift_Left (Unsigned_32 (Inst.Mem (Addr + 2)), 16)
             or Shift_Left (Unsigned_32 (Inst.Mem (Addr + 3)), 24);
      Status := Status_OK;
   end Mem_Load_I32;

   procedure Mem_Store_I32
     (Inst   : in out Instance;
      Addr   : Natural;
      Val    : Unsigned_32;
      Status : out Status_Code)
   is
   begin
      if not Inst.Active or else Inst.Mem_Bytes < 4 or else Addr > Inst.Mem_Bytes - 4 then
         Status := Status_Mem_Out_Of_Bounds;
         return;
      end if;
      Inst.Mem (Addr)     := Unsigned_8 (Val and 16#FF#);
      Inst.Mem (Addr + 1) := Unsigned_8 (Shift_Right (Val, 8) and 16#FF#);
      Inst.Mem (Addr + 2) := Unsigned_8 (Shift_Right (Val, 16) and 16#FF#);
      Inst.Mem (Addr + 3) := Unsigned_8 (Shift_Right (Val, 24) and 16#FF#);
      Status := Status_OK;
   end Mem_Store_I32;

   procedure Call_I32
     (Inst     : in out Instance;
      Func_Idx : Natural;
      Args     : Byte_Array;
      Arg0     : Unsigned_32;
      Arg1     : Unsigned_32;
      Arg_Cnt  : Natural;
      Result   : out Unsigned_32;
      Status   : out Status_Code)
   is
      pragma Unreferenced (Args);
      PC     : Positive;
      Opcode : Unsigned_8;
      St     : Status_Code;
      A, B   : Unsigned_32;
      Imm    : Unsigned_32;
      F_End  : Natural;
      Dummy  : Unsigned_32;

      procedure Push_I32 (V : Unsigned_32; S : out Status_Code) is
      begin
         if Inst.Op_Top >= Max_Op_Stack then
            S := Status_Stack_Overflow;
            return;
         end if;
         Inst.Op_Top := Inst.Op_Top + 1;
         Inst.Op_Stack (Inst.Op_Top) := (Kind => Kind_I32, I32 => V, I64 => 0);
         S := Status_OK;
      end Push_I32;

      procedure Pop_I32 (V : out Unsigned_32; S : out Status_Code) is
      begin
         if Inst.Op_Top = 0 then
            V := 0;
            S := Status_Stack_Underflow;
            return;
         end if;
         V := Inst.Op_Stack (Inst.Op_Top).I32;
         Inst.Op_Top := Inst.Op_Top - 1;
         S := Status_OK;
      end Pop_I32;
   begin
      Result := 0;
      if not Inst.Active or else not Inst.Mod_Ref.Valid
        or else Func_Idx >= Inst.Mod_Ref.Func_Count
        or else not Inst.Mod_Ref.Funcs (Func_Idx).Defined
      then
         Status := Status_Validation_Error;
         return;
      end if;

      Inst.Op_Top   := 0;
      Inst.Call_Top := 1;
      Inst.Ctrl_Top := 0;
      Inst.Call_Stack (1).Func_Idx := Func_Idx;
      Inst.Call_Stack (1).Ret_PC   := 0;
      Inst.Call_Stack (1).End_PC   := Inst.Mod_Ref.Funcs (Func_Idx).Code_End;
      for I in 0 .. Max_Locals - 1 loop
         Inst.Call_Stack (1).Locals (I) := (Kind => Kind_I32, I32 => 0, I64 => 0);
      end loop;
      if Arg_Cnt >= 1 then
         Inst.Call_Stack (1).Locals (0).I32 := Arg0;
      end if;
      if Arg_Cnt = 2 then
         Inst.Call_Stack (1).Locals (1).I32 := Arg1;
      end if;

      if Inst.Mod_Ref.Funcs (Func_Idx).Code_Start = 0 then
         Status := Status_Malformed_Module;
         return;
      end if;
      PC    := Inst.Mod_Ref.Funcs (Func_Idx).Code_Start;
      F_End := Inst.Mod_Ref.Funcs (Func_Idx).Code_End;

      --  Main non-recursive fuel-metered fetch/decode/execute loop
      while PC <= F_End loop
         if Inst.Fuel = 0 then
            Status := Status_Fuel_Exhausted;
            return;
         end if;
         Inst.Fuel := Inst.Fuel - 1;

         Opcode := Inst.Mod_Ref.Raw (PC);
         PC     := PC + 1;

         case Opcode is
            when Op_Nop =>
               null;

            when Op_Unreachable =>
               Status := Status_Unreachable_Trap;
               return;

            when Op_End =>
               exit when Inst.Ctrl_Top = 0;
               Inst.Ctrl_Top := Inst.Ctrl_Top - 1;

            when Op_Return =>
               exit;

            when Op_Drop =>
               Pop_I32 (Dummy, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;

            when Op_I32_Const =>
               Read_I32_LEB (Inst.Mod_Ref.Raw, PC, F_End, Imm, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               Push_I32 (Imm, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;

            when Op_Local_Get =>
               Read_U32_LEB (Inst.Mod_Ref.Raw, PC, F_End, Imm, St);
               if St /= Status_OK or else Imm >= Unsigned_32 (Max_Locals) then
                  Status := Status_Validation_Error;
                  return;
               end if;
               Push_I32 (Inst.Call_Stack (Inst.Call_Top).Locals (Natural (Imm)).I32, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;

            when Op_Local_Set =>
               Read_U32_LEB (Inst.Mod_Ref.Raw, PC, F_End, Imm, St);
               if St /= Status_OK or else Imm >= Unsigned_32 (Max_Locals) then
                  Status := Status_Validation_Error;
                  return;
               end if;
               Pop_I32 (A, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               Inst.Call_Stack (Inst.Call_Top).Locals (Natural (Imm)).I32 := A;

            when Op_Local_Tee =>
               Read_U32_LEB (Inst.Mod_Ref.Raw, PC, F_End, Imm, St);
               if St /= Status_OK or else Imm >= Unsigned_32 (Max_Locals) then
                  Status := Status_Validation_Error;
                  return;
               end if;
               Pop_I32 (A, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               Inst.Call_Stack (Inst.Call_Top).Locals (Natural (Imm)).I32 := A;
               Push_I32 (A, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;

            when Op_I32_Load =>
               Read_U32_LEB (Inst.Mod_Ref.Raw, PC, F_End, Dummy, St); -- align
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               Read_U32_LEB (Inst.Mod_Ref.Raw, PC, F_End, Imm, St);   -- offset
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               Pop_I32 (A, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               if A > Unsigned_32 (Max_Linear_Memory)
                 or else Imm > Unsigned_32 (Max_Linear_Memory) - A
               then
                  Status := Status_Mem_Out_Of_Bounds;
                  return;
               end if;
               Mem_Load_I32 (Inst, Natural (A + Imm), B, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               Push_I32 (B, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;

            when Op_I32_Store =>
               Read_U32_LEB (Inst.Mod_Ref.Raw, PC, F_End, Dummy, St); -- align
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               Read_U32_LEB (Inst.Mod_Ref.Raw, PC, F_End, Imm, St);   -- offset
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               Pop_I32 (B, St); -- value
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               Pop_I32 (A, St); -- base addr
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               if A > Unsigned_32 (Max_Linear_Memory)
                 or else Imm > Unsigned_32 (Max_Linear_Memory) - A
               then
                  Status := Status_Mem_Out_Of_Bounds;
                  return;
               end if;
               Mem_Store_I32 (Inst, Natural (A + Imm), B, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;

            when Op_I32_Add =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 (A + B, St); if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Sub =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 (A - B, St); if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Mul =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 (A * B, St); if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Div_U =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               if B = 0 then
                  Status := Status_Div_By_Zero;
                  return;
               end if;
               Push_I32 (A / B, St); if St /= Status_OK then Status := St; return; end if;

            when Op_I32_And =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 (A and B, St); if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Or =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 (A or B, St); if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Xor =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 (A xor B, St); if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Eqz =>
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 ((if A = 0 then 1 else 0), St);
               if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Eq =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 ((if A = B then 1 else 0), St);
               if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Ne =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 ((if A /= B then 1 else 0), St);
               if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Lt_U =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 ((if A < B then 1 else 0), St);
               if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Gt_U =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 ((if A > B then 1 else 0), St);
               if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Shl =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 (Shift_Left (A, Natural (B and 31)), St);
               if St /= Status_OK then Status := St; return; end if;

            when Op_I32_Shr_U =>
               Pop_I32 (B, St); if St /= Status_OK then Status := St; return; end if;
               Pop_I32 (A, St); if St /= Status_OK then Status := St; return; end if;
               Push_I32 (Shift_Right (A, Natural (B and 31)), St);
               if St /= Status_OK then Status := St; return; end if;

            when Op_Loop =>
               if PC > F_End or else Inst.Ctrl_Top >= Max_Ctrl_Stack then
                  Status := Status_Stack_Overflow;
                  return;
               end if;
               PC := PC + 1; -- skip blocktype
               Inst.Ctrl_Top := Inst.Ctrl_Top + 1;
               Inst.Ctrl_Stack (Inst.Ctrl_Top) :=
                 (Kind => Ctrl_Loop, Start_PC => PC, End_PC => F_End, Stack_H => Inst.Op_Top);

            when Op_Block =>
               if PC > F_End or else Inst.Ctrl_Top >= Max_Ctrl_Stack then
                  Status := Status_Stack_Overflow;
                  return;
               end if;
               PC := PC + 1; -- skip blocktype
               Inst.Ctrl_Top := Inst.Ctrl_Top + 1;
               Inst.Ctrl_Stack (Inst.Ctrl_Top) :=
                 (Kind => Ctrl_Block, Start_PC => PC, End_PC => F_End, Stack_H => Inst.Op_Top);

            when Op_Br_If =>
               Read_U32_LEB (Inst.Mod_Ref.Raw, PC, F_End, Imm, St);
               if St /= Status_OK or else Natural (Imm) >= Inst.Ctrl_Top then
                  Status := Status_Validation_Error;
                  return;
               end if;
               Pop_I32 (A, St);
               if St /= Status_OK then
                  Status := St;
                  return;
               end if;
               if A /= 0 then
                  declare
                     Target : constant Positive := Inst.Ctrl_Top - Natural (Imm);
                  begin
                     if Inst.Ctrl_Stack (Target).Kind = Ctrl_Loop then
                        PC := Inst.Ctrl_Stack (Target).Start_PC;
                        Inst.Ctrl_Top := Target;
                     end if;
                  end;
               end if;

            when others =>
               Status := Status_Unsupported_Feature;
               return;
         end case;
      end loop;

      if Inst.Mod_Ref.Types (Inst.Mod_Ref.Funcs (Func_Idx).Type_Idx).Result_Count = 1 then
         Pop_I32 (Result, St);
         if St /= Status_OK then
            Status := St;
            return;
         end if;
      end if;
      Status := Status_OK;
   end Call_I32;

end NakedWasm_Engine;
