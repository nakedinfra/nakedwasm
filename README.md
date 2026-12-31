<p align="center">
  <img src="assets/logo.svg" alt="NakedWasm logo" width="128" height="128" />
</p>

# NakedWasm

**Portable applications. Formally verifiable execution. Bounded resources. No conventional guest operating system.**

`NakedWasm` is a native, pure-SPARK WebAssembly Core 1.0 (subset) execution engine for [NakedInfra](https://github.com/nakedinfra). Zero C, zero Wasmtime/WasmEdge wrapping, zero POSIX, zero libc, zero JIT, zero recursion.

```text
Rust / C / C++ / Zig / Go / Java / Kotlin
                    |
             WebAssembly (.wasm)
                    |
                NakedWasm  (100% SPARK, bounded fuel & memory)
                    |
             NakedWASI (optional)
                    |
                 NakedABI
                    |
           NakedCore / NakedBus
                    |
                 NakedHyper
                    |
             Physical Hardware
```

## Verified Status (Honest Engineering Summary)

| Feature | Status | Evidence |
| --- | --- | --- |
| Binary decoder & validator (Core 1.0 subset) | **Implemented & Tested** | Magic/version, `Type`, `Function`, `Memory`, `Export`, `Code`, custom sections, LEB128 bounds |
| Fuel-metered non-recursive interpreter | **Implemented & Tested** | `add(19, 23) = 42`, `sum(10) = 55` (`loop`/`br_if`), `i32.load`/`i32.store`, `Status_Fuel_Exhausted`, `Status_Div_By_Zero`, `Status_Mem_Out_Of_Bounds` |
| Multi-instance linear memory isolation | **Verified live in QEMU** | **57 KB `nakedwasm_kernel.elf`** (`x86_64`, zero OS/libc/JIT): Instance 1 writes `0xCAFE_BABE`, Instance 2 reads `0` |
| SPARK flow analysis (`gnatprove --mode=flow`) | **Verified** | **13/13 subprograms**, 0 errors, 0 flow checks, 0 `pragma Assume` (full `--level=2` VC proof on `Decode_And_Validate`/`Call_I32` pending decomposition of large `Instance` record) |
| Floating point, `call`, `call_indirect`, tables, `data`/`elem` segments, official WebAssembly testsuite | **Planned (next milestone)** | Explicit `Status_Unsupported_Feature` returned for unimplemented opcodes |
| `NakedWASI` adapter & `NakedHyper` hypercall integration | **Planned** | Capability field present on `Instance` |

## License

Apache License 2.0 (`LICENSE`).
