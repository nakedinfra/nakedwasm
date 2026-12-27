------------------------------------------------------------------------------
--  NakedWasm — Formally Verifiable Bare-Metal WebAssembly Core 1.0 Engine  --
--  License: Apache-2.0 | 100% SPARK_Mode => On                             --
--                                                                          --
--  Zero OS | Zero libc | Zero JIT | Zero recursion | Bounded fuel & memory --
------------------------------------------------------------------------------
pragma SPARK_Mode (On);

with Interfaces; use Interfaces;

package NakedWasm
  with Pure, SPARK_Mode => On
is
   --  WebAssembly binary magic & version (RFC / Wasm Core 1.0)
   Wasm_Magic_0 : constant Unsigned_8 := 16#00#;
   Wasm_Magic_1 : constant Unsigned_8 := 16#61#; -- 'a'
   Wasm_Magic_2 : constant Unsigned_8 := 16#73#; -- 's'
   Wasm_Magic_3 : constant Unsigned_8 := 16#6D#; -- 'm'
   Wasm_Version : constant Unsigned_32 := 1;

   --  Value types (Core 1.0 subset: i32, i64)
   Val_I32 : constant Unsigned_8 := 16#7F#;
   Val_I64 : constant Unsigned_8 := 16#7E#;

   --  Section IDs
   Sec_Custom   : constant Unsigned_8 := 0;
   Sec_Type     : constant Unsigned_8 := 1;
   Sec_Import   : constant Unsigned_8 := 2;
   Sec_Function : constant Unsigned_8 := 3;
   Sec_Table    : constant Unsigned_8 := 4;
   Sec_Memory   : constant Unsigned_8 := 5;
   Sec_Global   : constant Unsigned_8 := 6;
   Sec_Export   : constant Unsigned_8 := 7;
   Sec_Start    : constant Unsigned_8 := 8;
   Sec_Element  : constant Unsigned_8 := 9;
   Sec_Code     : constant Unsigned_8 := 10;
   Sec_Data     : constant Unsigned_8 := 11;

   --  Explicit bounded instance limits (aligned with NakedABI / NakedHyper)
   Max_Module_Bytes  : constant := 4_096;
   Max_Types         : constant := 16;
   Max_Params        : constant := 8;
   Max_Funcs         : constant := 16;
   Max_Locals        : constant := 32;
   Max_Globals       : constant := 16;
   Max_Exports       : constant := 16;
   Max_Name_Len      : constant := 32;
   Max_Code_Len      : constant := 1_024;
   Max_Op_Stack      : constant := 64;
   Max_Call_Stack    : constant := 16;
   Max_Ctrl_Stack    : constant := 32;
   Max_Linear_Memory : constant := 65_536; -- 1 Wasm page (64 KiB) per instance
   Max_Instances     : constant := 4;

   type Byte_Array is array (Natural range <>) of Unsigned_8;
   subtype Module_Buf is Byte_Array (1 .. Max_Module_Bytes);
   subtype Name_Buf   is Byte_Array (1 .. Max_Name_Len);
   subtype Memory_Buf is Byte_Array (0 .. Max_Linear_Memory - 1);

   type Status_Code is
     (Status_OK,
      Status_Malformed_Module,
      Status_Unsupported_Feature,
      Status_Validation_Error,
      Status_Export_Not_Found,
      Status_Type_Mismatch,
      Status_Fuel_Exhausted,
      Status_Stack_Overflow,
      Status_Stack_Underflow,
      Status_Call_Depth_Exceeded,
      Status_Mem_Out_Of_Bounds,
      Status_Div_By_Zero,
      Status_Integer_Overflow,
      Status_Unreachable_Trap,
      Status_Unauthorized_Host_Call,
      Status_Instance_Limit);

   type Val_Kind is (Kind_I32, Kind_I64);

   type Wasm_Val is record
      Kind : Val_Kind    := Kind_I32;
      I32  : Unsigned_32 := 0;
      I64  : Unsigned_64 := 0;
   end record;

   type Func_Type is record
      Param_Count  : Natural range 0 .. Max_Params := 0;
      Result_Count : Natural range 0 .. 1          := 0;
      Params       : Val_Kind := Kind_I32; -- simplified uniform param check
      Result_Kind  : Val_Kind := Kind_I32;
   end record;

   type Func_Def is record
      Defined    : Boolean := False;
      Type_Idx   : Natural range 0 .. Max_Types - 1 := 0;
      Local_Cnt  : Natural range 0 .. Max_Locals    := 0;
      Code_Start : Natural range 0 .. Max_Module_Bytes := 0;
      Code_End   : Natural range 0 .. Max_Module_Bytes := 0;
   end record;

   type Export_Entry is record
      Used     : Boolean := False;
      Kind     : Unsigned_8 := 0; -- 0 = func, 2 = memory
      Index    : Natural range 0 .. Max_Funcs - 1 := 0;
      Name_Len : Natural range 0 .. Max_Name_Len  := 0;
      Name     : Name_Buf := [others => 0];
   end record;

   type Global_Entry is record
      Mutable : Boolean  := False;
      Val     : Wasm_Val := (others => <>);
   end record;

   type Type_Array   is array (0 .. Max_Types - 1)   of Func_Type;
   type Func_Array   is array (0 .. Max_Funcs - 1)   of Func_Def;
   type Export_Array is array (0 .. Max_Exports - 1) of Export_Entry;
   type Global_Array is array (0 .. Max_Globals - 1) of Global_Entry;

   type Module is record
      Valid        : Boolean := False;
      Raw_Len      : Natural range 0 .. Max_Module_Bytes := 0;
      Raw          : Module_Buf := [others => 0];
      Type_Count   : Natural range 0 .. Max_Types   := 0;
      Types        : Type_Array := [others => (others => <>)];
      Func_Count   : Natural range 0 .. Max_Funcs   := 0;
      Funcs        : Func_Array := [others => (others => <>)];
      Export_Count : Natural range 0 .. Max_Exports := 0;
      Exports      : Export_Array := [others => (others => <>)];
      Global_Count : Natural range 0 .. Max_Globals := 0;
      Globals      : Global_Array := [others => (others => <>)];
      Has_Memory   : Boolean := False;
      Mem_Size     : Natural range 0 .. Max_Linear_Memory := 0;
   end record;

   --  Explicit stacks (zero recursion!)
   type Op_Stack_Arr is array (1 .. Max_Op_Stack) of Wasm_Val;
   type Local_Arr    is array (0 .. Max_Locals - 1) of Wasm_Val;

   type Call_Frame is record
      Func_Idx  : Natural range 0 .. Max_Funcs - 1     := 0;
      Ret_PC    : Natural range 0 .. Max_Module_Bytes  := 0;
      End_PC    : Natural range 0 .. Max_Module_Bytes  := 0;
      Locals    : Local_Arr := [others => (others => <>)];
   end record;

   type Call_Stack_Arr is array (1 .. Max_Call_Stack) of Call_Frame;

   type Ctrl_Kind is (Ctrl_Block, Ctrl_Loop, Ctrl_If);
   type Ctrl_Frame is record
      Kind       : Ctrl_Kind := Ctrl_Block;
      Start_PC   : Natural range 0 .. Max_Module_Bytes := 0;
      End_PC     : Natural range 0 .. Max_Module_Bytes := 0;
      Stack_H    : Natural range 0 .. Max_Op_Stack     := 0;
   end record;

   type Ctrl_Stack_Arr is array (1 .. Max_Ctrl_Stack) of Ctrl_Frame;

   --  Independent isolated Wasm instance
   type Instance is record
      Active      : Boolean     := False;
      Fuel        : Unsigned_64 := 0;
      Fuel_Limit  : Unsigned_64 := 0;
      Caps        : Unsigned_64 := 0;
      Mod_Ref     : Module;
      Mem_Bytes   : Natural range 0 .. Max_Linear_Memory := 0;
      Mem         : Memory_Buf := [others => 0];
      Globals     : Global_Array := [others => (others => <>)];
      Op_Top      : Natural range 0 .. Max_Op_Stack   := 0;
      Op_Stack    : Op_Stack_Arr := [others => (others => <>)];
      Call_Top    : Natural range 0 .. Max_Call_Stack := 0;
      Call_Stack  : Call_Stack_Arr := [others => (others => <>)];
      Ctrl_Top    : Natural range 0 .. Max_Ctrl_Stack := 0;
      Ctrl_Stack  : Ctrl_Stack_Arr := [others => (others => <>)];
   end record;

   --  Core WebAssembly 1.0 opcodes
   Op_Unreachable : constant Unsigned_8 := 16#00#;
   Op_Nop         : constant Unsigned_8 := 16#01#;
   Op_Block       : constant Unsigned_8 := 16#02#;
   Op_Loop        : constant Unsigned_8 := 16#03#;
   Op_If          : constant Unsigned_8 := 16#04#;
   Op_Else        : constant Unsigned_8 := 16#05#;
   Op_End         : constant Unsigned_8 := 16#0B#;
   Op_Br          : constant Unsigned_8 := 16#0C#;
   Op_Br_If       : constant Unsigned_8 := 16#0D#;
   Op_Return      : constant Unsigned_8 := 16#0F#;
   Op_Call        : constant Unsigned_8 := 16#10#;
   Op_Drop        : constant Unsigned_8 := 16#1A#;
   Op_Select      : constant Unsigned_8 := 16#1B#;
   Op_Local_Get   : constant Unsigned_8 := 16#20#;
   Op_Local_Set   : constant Unsigned_8 := 16#21#;
   Op_Local_Tee   : constant Unsigned_8 := 16#22#;
   Op_Global_Get  : constant Unsigned_8 := 16#23#;
   Op_Global_Set  : constant Unsigned_8 := 16#24#;
   Op_I32_Load    : constant Unsigned_8 := 16#28#;
   Op_I32_Store   : constant Unsigned_8 := 16#36#;
   Op_I32_Const   : constant Unsigned_8 := 16#41#;
   Op_I64_Const   : constant Unsigned_8 := 16#42#;
   Op_I32_Eqz     : constant Unsigned_8 := 16#45#;
   Op_I32_Eq      : constant Unsigned_8 := 16#46#;
   Op_I32_Ne      : constant Unsigned_8 := 16#47#;
   Op_I32_Lt_S    : constant Unsigned_8 := 16#48#;
   Op_I32_Lt_U    : constant Unsigned_8 := 16#49#;
   Op_I32_Gt_S    : constant Unsigned_8 := 16#4A#;
   Op_I32_Gt_U    : constant Unsigned_8 := 16#4B#;
   Op_I32_Le_S    : constant Unsigned_8 := 16#4C#;
   Op_I32_Ge_S    : constant Unsigned_8 := 16#4E#;
   Op_I32_Add     : constant Unsigned_8 := 16#6A#;
   Op_I32_Sub     : constant Unsigned_8 := 16#6B#;
   Op_I32_Mul     : constant Unsigned_8 := 16#6C#;
   Op_I32_Div_S   : constant Unsigned_8 := 16#6D#;
   Op_I32_Div_U   : constant Unsigned_8 := 16#6E#;
   Op_I32_Rem_S   : constant Unsigned_8 := 16#6F#;
   Op_I32_Rem_U   : constant Unsigned_8 := 16#70#;
   Op_I32_And     : constant Unsigned_8 := 16#71#;
   Op_I32_Or      : constant Unsigned_8 := 16#72#;
   Op_I32_Xor     : constant Unsigned_8 := 16#73#;
   Op_I32_Shl     : constant Unsigned_8 := 16#74#;
   Op_I32_Shr_S   : constant Unsigned_8 := 16#75#;
   Op_I32_Shr_U   : constant Unsigned_8 := 16#76#;
   Op_I64_Add     : constant Unsigned_8 := 16#7C#;
   Op_I64_Sub     : constant Unsigned_8 := 16#7D#;
   Op_I64_Mul     : constant Unsigned_8 := 16#7E#;

end NakedWasm;
