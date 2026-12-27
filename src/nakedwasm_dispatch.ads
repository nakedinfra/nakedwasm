------------------------------------------------------------------------------
--  NakedWasm Dispatch — Import Section & Data Segment Parser (SPARK)       --
--  License: Apache-2.0 | 100% SPARK_Mode => On                             --
--                                                                          --
--  Decodes Wasm Core 1.0 Import (0x02) and Data (0x0B) sections into       --
--  bounded tables so host adapters (NakedWASI) dispatch without globals.   --
------------------------------------------------------------------------------
pragma SPARK_Mode (On);

with Interfaces; use Interfaces;
with NakedWasm;  use NakedWasm;

package NakedWasm_Dispatch
  with SPARK_Mode => On
is
   Max_Imports : constant := 16;

   type Import_Entry is record
      Used     : Boolean := False;
      Mod_Len  : Natural range 0 .. Max_Name_Len := 0;
      Mod_Name : Name_Buf := [others => 0];
      Fn_Len   : Natural range 0 .. Max_Name_Len := 0;
      Fn_Name  : Name_Buf := [others => 0];
      Type_Idx : Natural range 0 .. Max_Types - 1 := 0;
   end record;

   type Import_Array is array (0 .. Max_Imports - 1) of Import_Entry;

   type Import_Table is record
      Count   : Natural range 0 .. Max_Imports := 0;
      Entries : Import_Array := [others => (others => <>)];
   end record;

   --  Parse an Import section payload (kind = 0x00 func imports only; fails closed on others).
   procedure Parse_Import_Section
     (Payload : Byte_Array;
      Table   : in out Import_Table;
      Status  : out Status_Code)
   with
     Global => null,
     Pre    => Payload'First = 1 and then Payload'Length <= Max_Module_Bytes;

   --  Apply an active Data segment (memidx=0, i32.const offset, bytes) into Instance.Mem.
   procedure Apply_Data_Segment
     (Offset : Natural;
      Data   : Byte_Array;
      Inst   : in out Instance;
      Status : out Status_Code)
   with
     Global => null,
     Pre    => Data'Length <= Max_Linear_Memory
               and then (if Data'Length > 0 then Data'Last < Natural'Last);

end NakedWasm_Dispatch;
