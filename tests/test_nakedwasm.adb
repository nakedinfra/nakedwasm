------------------------------------------------------------------------------
--  test_nakedwasm — Real WebAssembly Core 1.0 Binary Execution Test Suite  --
--  License: Apache-2.0                                                     --
------------------------------------------------------------------------------
with Ada.Text_IO;      use Ada.Text_IO;
with Interfaces;       use Interfaces;
with NakedWasm;        use NakedWasm;
with NakedWasm_Engine; use NakedWasm_Engine;

procedure Test_NakedWasm is
   --  Real compiled Wasm module: (module (func (export "add") (param i32 i32) (result i32) local.get 0 local.get 1 i32.add))
   Add_Wasm : constant Byte_Array :=
     [16#00#, 16#61#, 16#73#, 16#6D#, 16#01#, 16#00#, 16#00#, 16#00#, -- magic + v1
      16#01#, 16#07#, 16#01#, 16#60#, 16#02#, 16#7F#, 16#7F#, 16#01#, 16#7F#, -- type: (i32,i32)->i32
      16#03#, 16#02#, 16#01#, 16#00#,                                          -- func section
      16#07#, 16#07#, 16#01#, 16#03#, Character'Pos ('a'), Character'Pos ('d'), Character'Pos ('d'), 16#00#, 16#00#, -- export "add"
      16#0A#, 16#09#, 16#01#, 16#07#, 16#00#, 16#20#, 16#00#, 16#20#, 16#01#, 16#6A#, 16#0B#]; -- code

   --  Real Wasm module with memory + loop: sum(n) = 1 + .. + n
   --  local 0 = n, local 1 = acc
   Sum_Wasm : constant Byte_Array :=
     [16#00#, 16#61#, 16#73#, 16#6D#, 16#01#, 16#00#, 16#00#, 16#00#,
      16#01#, 16#06#, 16#01#, 16#60#, 16#01#, 16#7F#, 16#01#, 16#7F#, -- (i32)->i32
      16#03#, 16#02#, 16#01#, 16#00#,
      16#05#, 16#03#, 16#01#, 16#00#, 16#01#,                         -- memory min=1 page (64 KiB)
      16#07#, 16#07#, 16#01#, 16#03#, Character'Pos ('s'), Character'Pos ('u'), Character'Pos ('m'), 16#00#, 16#00#,
      16#0A#, 16#1B#, 16#01#, 16#19#, 16#01#, 16#01#, 16#7F#,         -- 1 local i32
        16#03#, 16#40#,                                               -- loop (void)
          16#20#, 16#01#, 16#20#, 16#00#, 16#6A#, 16#21#, 16#01#,     -- acc = acc + n
          16#20#, 16#00#, 16#41#, 16#01#, 16#6B#, 16#22#, 16#00#,     -- n = n - 1 (tee)
          16#0D#, 16#00#,                                             -- br_if 0 (while n != 0)
        16#0B#,                                                       -- end loop
        16#20#, 16#01#,                                               -- local.get acc
      16#0B#];                                                        -- end func

   Bad_Magic : constant Byte_Array := [1, 2, 3, 4, 5, 6, 7, 8];
   Empty_B   : constant Byte_Array (1 .. 0) := [];

   M_Add, M_Sum : Module;
   I1, I2       : Instance;
   St           : Status_Code;
   Fn_Idx       : Natural;
   Res          : Unsigned_32;
   Val          : Unsigned_32;
begin
   --  1. Malformed module rejected
   Decode_And_Validate (Bad_Magic, M_Add, St);
   pragma Assert (St = Status_Malformed_Module and then not M_Add.Valid);
   Put_Line ("[PASS] Malformed Wasm magic rejected");

   --  2. Decode, validate, instantiate, execute add(19, 23) = 42
   Decode_And_Validate (Add_Wasm, M_Add, St);
   pragma Assert (St = Status_OK and then M_Add.Valid);
   Instantiate (M_Add, I1, Fuel_Limit => 100, Caps => 0, Status => St);
   pragma Assert (St = Status_OK);
   Find_Export_Func (I1, "add", Fn_Idx, St);
   pragma Assert (St = Status_OK and then Fn_Idx = 0);
   Call_I32 (I1, Fn_Idx, Empty_B, 19, 23, 2, Res, St);
   pragma Assert (St = Status_OK and then Res = 42);
   Put_Line ("[PASS] Executed Wasm add(19, 23) = 42");

   --  3. Execute loop-based sum(10) = 55
   Decode_And_Validate (Sum_Wasm, M_Sum, St);
   pragma Assert (St = Status_OK and then M_Sum.Valid and then M_Sum.Has_Memory);
   Instantiate (M_Sum, I1, Fuel_Limit => 1000, Caps => 0, Status => St);
   pragma Assert (St = Status_OK);
   Find_Export_Func (I1, "sum", Fn_Idx, St);
   pragma Assert (St = Status_OK);
   Call_I32 (I1, Fn_Idx, Empty_B, 10, 0, 1, Res, St);
   pragma Assert (St = Status_OK and then Res = 55);
   Put_Line ("[PASS] Executed Wasm loop sum(10) = 55");

   --  4. Fuel exhaustion stops runaway loop deterministically
   Instantiate (M_Sum, I1, Fuel_Limit => 20, Caps => 0, Status => St);
   Call_I32 (I1, Fn_Idx, Empty_B, 100, 0, 1, Res, St);
   pragma Assert (St = Status_Fuel_Exhausted);
   Put_Line ("[PASS] Fuel exhaustion trapped cleanly (Status_Fuel_Exhausted)");

   --  5. Linear memory bounds + multi-instance isolation
   Instantiate (M_Sum, I1, Fuel_Limit => 100, Caps => 0, Status => St);
   Instantiate (M_Sum, I2, Fuel_Limit => 100, Caps => 0, Status => St);
   Mem_Store_I32 (I1, 0, 16#CAFE_BABE#, St);
   pragma Assert (St = Status_OK);
   Mem_Load_I32 (I1, 0, Val, St);
   pragma Assert (St = Status_OK and then Val = 16#CAFE_BABE#);
   Mem_Load_I32 (I2, 0, Val, St);
   pragma Assert (St = Status_OK and then Val = 0); -- isolated!
   Mem_Store_I32 (I1, 65_533, 1, St);
   pragma Assert (St = Status_Mem_Out_Of_Bounds);
   Put_Line ("[PASS] Linear memory isolation & OOB trap enforced");

   Put_Line ("ALL NAKEDWASM TESTS PASSED");
end Test_NakedWasm;
