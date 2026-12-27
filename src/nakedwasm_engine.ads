------------------------------------------------------------------------------
--  NakedWasm Engine — Binary Decoder, Validator & Fuel-Metered Interpreter --
--  License: Apache-2.0 | 100% SPARK_Mode => On | Zero Recursion            --
------------------------------------------------------------------------------
pragma SPARK_Mode (On);

with Interfaces; use Interfaces;
with NakedWasm;  use NakedWasm;

package NakedWasm_Engine
  with SPARK_Mode => On
is
   --  Decode & validate a WebAssembly Core 1.0 binary module.
   procedure Decode_And_Validate
     (Bytes  : Byte_Array;
      M      : in out Module;
      Status : out Status_Code)
   with
     Global => null,
     Pre    => Bytes'Length <= Max_Module_Bytes
               and then (if Bytes'Length > 0 then Bytes'Last < Natural'Last);

   --  Instantiate a validated module into an isolated, fuel-bounded Instance.
   procedure Instantiate
     (M          : Module;
      Inst       : in out Instance;
      Fuel_Limit : Unsigned_64;
      Caps       : Unsigned_64;
      Status     : out Status_Code)
   with
     Global => null,
     Pre    => M.Valid;

   --  Look up an exported function index by ASCII name.
   procedure Find_Export_Func
     (Inst   : Instance;
      Name   : String;
      Idx    : out Natural;
      Status : out Status_Code)
   with
     Global => null,
     Pre    => Name'Length <= Max_Name_Len;

   --  Call an exported i32 function with 0, 1, or 2 i32 arguments (non-recursive).
   procedure Call_I32
     (Inst     : in out Instance;
      Func_Idx : Natural;
      Args     : Byte_Array; -- ignored placeholder; use Arg_Count below
      Arg0     : Unsigned_32;
      Arg1     : Unsigned_32;
      Arg_Cnt  : Natural;
      Result   : out Unsigned_32;
      Status   : out Status_Code)
   with
     Global => null,
     Pre    => Func_Idx < Max_Funcs and then Arg_Cnt <= 2 and then Args'Length = 0;

   --  Read / write bounded 32-bit little-endian value from an instance's linear memory.
   procedure Mem_Load_I32
     (Inst   : Instance;
      Addr   : Natural;
      Val    : out Unsigned_32;
      Status : out Status_Code)
   with Global => null;

   procedure Mem_Store_I32
     (Inst   : in out Instance;
      Addr   : Natural;
      Val    : Unsigned_32;
      Status : out Status_Code)
   with Global => null;

end NakedWasm_Engine;
