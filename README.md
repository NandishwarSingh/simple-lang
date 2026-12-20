# Simple

A small systems programming language that compiles `.simp` files to native
executables. Memory is freed by reference counting (no garbage collector),
threads talk only through channels, errors are values, and the compiler carries
its own embedded backend.

[The book](docs/book/README.md) · [Compiler internals](docs/internals/README.md) · [Spec](docs/spec.md) · [Performance lab](perf/README.md)

<p align="center">
  <img src="docs/images/raytracer.png" width="400" alt="Ray-traced scene: red, green and glass spheres with reflections and soft shadows on a grey floor under a blue sky">
</p>

<p align="center"><i>Rendered by <a href="examples/raytracer_pure.simp">examples/raytracer_pure.simp</a>: 270 lines of Simple, no C and no libraries, a pool of worker threads. 0.49 s on an Apple M5.</i></p>

```console
$ cat examples/hello.simp
fn main() {
    print("hello, world");
}
$ ./simplec run examples/hello.simp
hello, world
```

## Build

Needs a C++17 compiler and `make`. The backend ([QBE](https://c9x.me/compile/),
MIT) is embedded in `src/qbe/`, so there is nothing else to install; `cc`
assembles and links the programs you compile.

```sh
make          # builds ./simplec
make test     # compiles and runs every example and checks its output
```

```sh
./simplec program.simp                 # compile to ./program (keeps program.ssa and program.s)
./simplec program.simp -o out          # choose the output name
./simplec run program.simp             # compile and run
./simplec program.simp --emit-ssa      # print the QBE IR
./simplec program.simp --no-opt        # skip the optimizer
./simplec program.simp --target amd64_sysv
```

Targets: `arm64`, `arm64_apple`, `amd64_sysv`, `amd64_apple`, `rv64`. The
intermediate `.ssa` and `.s` files are kept so you can read what your code
turned into.

## Performance

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/gauntlet-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/images/gauntlet-light.svg">
    <img alt="Bar chart: the gauntlet benchmark takes Rust 0.28 s, Simple 0.42 s, C++ 0.44 s, C 0.45 s, Zig 0.46 s, Swift 0.53 s, Go 0.76 s" src="docs/images/gauntlet-light.svg">
  </picture>
</p>

<p align="center"><i>The gauntlet: one program mixing struct copies, string churn, sorting, deep recursion and matrix multiply. Median of 9 runs, Apple M5, 12 Dec 2026. <a href="perf/results/v0.95-2026-12.md">Every benchmark and its numbers</a>.</i></p>

The [performance lab](perf/README.md) runs 14 benchmarks with the same
algorithm in Simple, C, C++, Rust, Zig, Swift and Go, and checks that all seven
print the same result. On the latest run Simple is within 6% of C or faster on
6 of the 14, and the median across all 14 is 1.29x C.

| Benchmark | Simple vs C | What it stresses |
|---|---:|---|
| gauntlet | 0.93x | the mixed workload above |
| primes | 0.94x | integer loops |
| chanping | 0.96x | channel round trips between threads |
| sieve, bitops | 1.00x | arrays and bit operations |
| fib | 1.06x | call overhead |
| vectorstorm | 1.96x | float SIMD; about 5.6x before the auto-vectorizer |
| matmul, sortint | 2.50x | 20 ms runs, so one timer step moves the ratio a lot |
| nbody | 5.50x | arrays of structs; the biggest gap left |

The ranked list of what to optimize next is in
[docs/optimization-plan.md](docs/optimization-plan.md).

## What works (v0.95)

- Types: `int`, `i8` to `i64`, `u8` to `u64`, `float` and `f32` (IEEE 754),
  `bool`, `str`, structs, fixed arrays, `list T`, `map K V`, channels, raw pointers.
- Value semantics everywhere. Lists are copy-on-write, strings compare by
  content, and everything on the heap is freed by ARC (checked with `leaks`).
- Errors as values: `fail("msg")` and multiple returns, `fn f() -> (int, error)`.
  No exceptions.
- Concurrency: `spawn` and `chan T(n)` with `send` and `recv`. Threads share no
  memory, so a data race can't be written.
- `unsafe { }` blocks with raw pointers, `extern fn` to call C, and `&f` to hand
  C a Simple function to call back.
- Modules with `import`, file and argument I/O, bounds-checked arrays.
- [`lib/json.simp`](lib/README.md): JSON parsing and writing, in Simple itself.
- An optimizer with inlining, strength reduction, dead-code elimination and an
  auto-vectorizer that emits 128-bit NEON or SSE code for element-wise float
  loops. Its output is bit-identical to the scalar path.

Freestanding (bare-metal) builds are planned, not done.

## Programs written in Simple

- [`nes/`](nes/README.md): a NES emulator. The 6502 CPU passes nestest and
  matches its log cycle for cycle, and the PPU, APU and cartridge mappers are
  enough to run a real game.
- [`examples/raytracer_pure.simp`](examples/raytracer_pure.simp): the image at
  the top. Its output is byte-identical on arm64 and x86_64.
- [`examples/raytracer.simp`](examples/raytracer.simp): the same scene in 16.16
  fixed point with an orbiting camera in an SDL2 window. 28.8 million primary
  rays over 240 frames at 7 million rays a second, with no leaked bytes.
- [`examples/plasma.simp`](examples/plasma.simp): an animated plasma field
  drawn by four worker threads that send finished rows over a channel. About
  1,100 frames a second headless.

```sh
sh tools/build_raytracer.sh && ./build/raytracer       # needs SDL2 (brew install sdl2)
./simplec examples/plasma.simp --link SDL2 --libdir /opt/homebrew/lib -o plasma && ./plasma
```

## How it compiles

```text
source.simp
  -> lexer, parser, type checker        src/lexer.cpp, parser.cpp, sema.cpp
  -> MIR and optimizer passes           src/codegen.cpp
  -> QBE IR                             src/codegen.cpp
  -> assembly                           embedded QBE, src/qbe/
  -> native executable                  cc assembles and links
```

QBE does register allocation and instruction selection. It is embedded rather
than called as a separate program, and carries our ARM64 patches (immediate
operands, `csel` if-conversion, `tst`), each marked `simple(v0.55)`.

## Platforms

The test suite and all 14 benchmarks give identical results on:

| Host | Compiler | Tests | Benchmarks |
|---|---|---|---|
| macOS arm64 | clang | pass | all correct |
| macOS x86_64 (`--target amd64_apple`) | clang | pass | all correct |
| Linux x86_64 (under QEMU) | gcc 13 | pass | all correct |

## Repository

```text
src/        the compiler (C++17)
src/qbe/    the embedded backend (C99, MIT, with our ARM64 patches)
examples/   sample programs
nes/        the NES emulator
tests/      test runner and expected outputs
docs/       the book, compiler internals, spec
perf/       the performance lab and its results
```

[AI_GUIDE.md](AI_GUIDE.md) is a short rules-first reference for code assistants that write Simple.
