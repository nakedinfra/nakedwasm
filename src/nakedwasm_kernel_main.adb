------------------------------------------------------------------------------
--  NakedWasm Bare-Metal QEMU Kernel (x86_64, zero OS, zero libc, zero JIT) --
--  License: Apache-2.0                                                     --
------------------------------------------------------------------------------
with Interfaces;       use Interfaces;
with NakedCore.Boot;
with NakedCore.Drivers.Serial;
with NakedWasm;        use NakedWasm;
with NakedWasm_Engine; use NakedWasm_Engine;

procedure NakedWasm_Kernel_Main is
   package Ser renames NakedCore.Drivers.Serial;

   Add_Wasm : constant Byte_Array :=
     [16#00#, 16#61#, 16#73#, 16#6D#, 16#01#, 16#00#, 16#00#, 16#00#,
      16#01#, 16#07#, 16#01#, 16#60#, 16#02#, 16#7F#, 16#7F#, 16#01#, 16#7F#,
      16#03#, 16#02#, 16#01#, 16#00#,
      16#07#, 16#07#, 16#01#, 16#03#, Character'Pos ('a'), Character'Pos ('d'), Character'Pos ('d'), 16#00#, 16#00#,
      16#0A#, 16#09#, 16#01#, 16#07#, 16#00#, 16#20#, 16#00#, 16#20#, 16#01#, 16#6A#, 16#0B#];

   Sum_Wasm : constant Byte_Array :=
     [16#00#, 16#61#, 16#73#, 16#6D#, 16#01#, 16#00#, 16#00#, 16#00#,
      16#01#, 16#06#, 16#01#, 16#60#, 16#01#, 16#7F#, 16#01#, 16#7F#,
      16#03#, 16#02#, 16#01#, 16#00#,
      16#05#, 16#03#, 16#01#, 16#00#, 16#01#,
      16#07#, 16#07#, 16#01#, 16#03#, Character'Pos ('s'), Character'Pos ('u'), Character'Pos ('m'), 16#00#, 16#00#,
      16#0A#, 16#1B#, 16#01#, 16#19#, 16#01#, 16#01#, 16#7F#,
        16#03#, 16#40#,
          16#20#, 16#01#, 16#20#, 16#00#, 16#6A#, 16#21#, 16#01#,
          16#20#, 16#00#, 16#41#, 16#01#, 16#6B#, 16#22#, 16#00#,
          16#0D#, 16#00#,
        16#0B#,
        16#20#, 16#01#,
      16#0B#];

   Empty_B : constant Byte_Array (1 .. 0) := [];

   --  Static .bss instances (zero boot stack bloat)
   M_Add, M_Sum : Module;
   I1, I2       : Instance;
   St           : Status_Code;
   Fn_Idx       : Natural;
   Res, Val     : Unsigned_32;
begin
   NakedCore.Boot.Initialize (Emit_Banner => True);
   Ser.Put_Line ("[NakedWasm] Booting pure-SPARK WebAssembly Core 1.0 engine (zero OS/JIT)...");

   Decode_And_Validate (Add_Wasm, M_Add, St);
   if St /= Status_OK then NakedCore.Boot.Panic ("add.wasm decode failed"); end if;
   Instantiate (M_Add, I1, 100, 0, St);
   Find_Export_Func (I1, "add", Fn_Idx, St);
   Call_I32 (I1, Fn_Idx, Empty_B, 19, 23, 2, Res, St);
   if St /= Status_OK or else Res /= 42 then NakedCore.Boot.Panic ("add(19,23) wrong"); end if;
   Ser.Put_String ("[PASS] Wasm add(19, 23) = "); Ser.Put_U64 (NakedCore.Word_64 (Res)); Ser.New_Line;

   Decode_And_Validate (Sum_Wasm, M_Sum, St);
   Instantiate (M_Sum, I1, 1000, 0, St);
   Find_Export_Func (I1, "sum", Fn_Idx, St);
   Call_I32 (I1, Fn_Idx, Empty_B, 10, 0, 1, Res, St);
   if St /= Status_OK or else Res /= 55 then NakedCore.Boot.Panic ("sum(10) wrong"); end if;
   Ser.Put_String ("[PASS] Wasm loop sum(10) = "); Ser.Put_U64 (NakedCore.Word_64 (Res)); Ser.New_Line;

   Instantiate (M_Sum, I1, 20, 0, St);
   Call_I32 (I1, Fn_Idx, Empty_B, 100, 0, 1, Res, St);
   if St /= Status_Fuel_Exhausted then NakedCore.Boot.Panic ("fuel meter failed"); end if;
   Ser.Put_Line ("[PASS] Fuel exhaustion trapped cleanly (Status_Fuel_Exhausted)");

   Instantiate (M_Sum, I2, 100, 0, St);
   Mem_Store_I32 (I1, 0, 16#CAFE_BABE#, St);
   Mem_Load_I32 (I2, 0, Val, St);
   if Val /= 0 then NakedCore.Boot.Panic ("memory isolation broken"); end if;
   Ser.Put_Line ("[PASS] Multi-instance linear memory isolation verified");

   Ser.Put_Line ("[NakedWasm] ALL BARE-METAL WASM TESTS PASSED");
   loop null; end loop;
end NakedWasm_Kernel_Main;
