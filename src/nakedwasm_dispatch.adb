------------------------------------------------------------------------------
--  NakedWasm Dispatch Body (100% SPARK_Mode => On)                         --
--  License: Apache-2.0                                                     --
------------------------------------------------------------------------------
pragma SPARK_Mode (On);

package body NakedWasm_Dispatch
  with SPARK_Mode => On
is
   procedure Read_U32
     (Buf    : Byte_Array;
      Pos    : in out Positive;
      Limit  : Natural;
      Val    : out Unsigned_32;
      Status : out Status_Code)
   with
     Global => null,
     Pre    => Buf'First = 1 and then Limit <= Buf'Last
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
         B := Buf (Pos);
         if Pos < Positive'Last then
            Pos := Pos + 1;
         else
            Status := Status_Malformed_Module;
            return;
         end if;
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
   end Read_U32;

   procedure Parse_Import_Section
     (Payload : Byte_Array;
      Table   : in out Import_Table;
      Status  : out Status_Code)
   is
      Pos   : Positive := 1;
      Limit : constant Natural := Payload'Length;
      Cnt   : Unsigned_32;
      MLen  : Unsigned_32;
      FLen  : Unsigned_32;
      Kind  : Unsigned_8;
      TIdx  : Unsigned_32;
      St    : Status_Code;
   begin
      Table.Count := 0;
      for I in 0 .. Max_Imports - 1 loop
         Table.Entries (I).Used     := False;
         Table.Entries (I).Mod_Len  := 0;
         Table.Entries (I).Fn_Len   := 0;
         Table.Entries (I).Type_Idx := 0;
      end loop;
      if Limit = 0 then
         Status := Status_Malformed_Module;
         return;
      end if;

      Read_U32 (Payload, Pos, Limit, Cnt, St);
      if St /= Status_OK or else Cnt > Unsigned_32 (Max_Imports) then
         Status := Status_Unsupported_Feature;
         return;
      end if;
      Table.Count := Natural (Cnt);

      for I in 0 .. Natural (Cnt) - 1 loop
         Read_U32 (Payload, Pos, Limit, MLen, St);
         if St /= Status_OK or else MLen > Unsigned_32 (Max_Name_Len)
           or else Natural (MLen) > Limit - (Pos - 1)
         then
            Status := Status_Malformed_Module;
            return;
         end if;
         Table.Entries (I).Mod_Len := Natural (MLen);
         for K in 1 .. Natural (MLen) loop
            Table.Entries (I).Mod_Name (K) := Payload (Pos);
            Pos := Pos + 1;
         end loop;

         Read_U32 (Payload, Pos, Limit, FLen, St);
         if St /= Status_OK or else FLen > Unsigned_32 (Max_Name_Len)
           or else Natural (FLen) > Limit - (Pos - 1)
         then
            Status := Status_Malformed_Module;
            return;
         end if;
         Table.Entries (I).Fn_Len := Natural (FLen);
         for K in 1 .. Natural (FLen) loop
            Table.Entries (I).Fn_Name (K) := Payload (Pos);
            Pos := Pos + 1;
         end loop;

         if Pos > Limit then
            Status := Status_Malformed_Module;
            return;
         end if;
         Kind := Payload (Pos);
         Pos  := Pos + 1;
         if Kind /= 0 then
            Status := Status_Unsupported_Feature; -- only func imports in Core 1.0 subset
            return;
         end if;

         Read_U32 (Payload, Pos, Limit, TIdx, St);
         if St /= Status_OK or else TIdx >= Unsigned_32 (Max_Types) then
            Status := Status_Validation_Error;
            return;
         end if;
         Table.Entries (I).Type_Idx := Natural (TIdx);
         Table.Entries (I).Used     := True;
      end loop;

      Status := Status_OK;
   end Parse_Import_Section;

   procedure Apply_Data_Segment
     (Offset : Natural;
      Data   : Byte_Array;
      Inst   : in out Instance;
      Status : out Status_Code)
   is
   begin
      if not Inst.Active or else Offset > Inst.Mem_Bytes
        or else Data'Length > Inst.Mem_Bytes - Offset
      then
         Status := Status_Mem_Out_Of_Bounds;
         return;
      end if;
      for I in 0 .. Data'Length - 1 loop
         Inst.Mem (Offset + I) := Data (Data'First + I);
      end loop;
      Status := Status_OK;
   end Apply_Data_Segment;

end NakedWasm_Dispatch;
