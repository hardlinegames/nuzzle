# Nuzzle

Nuzzle is a small, statically typed programming language for fast native Linux programs.
Source files use the **`.nuz`** or **`.nuzzle`** extension.
The compiler is called **`nuz`**, is written in [Blood](https://blood-lang.org), and emits x86-64 machine code and a static ELF64 file directly.
There is no C step in between, no external linker, no runtime library, and no garbage collector.

> **Status: 26.1.0.10 (early version).**
> Nuzzle is a working, self-contained compiler for a clearly limited language.
> It is not ready for production software yet. The exact limits are listed below.

## Why Nuzzle?

Nuzzle is built around four goals:

1. **Fast programs, low resource use.**
   Every Nuzzle program becomes native x86-64 code. Binaries are static, typically 4 to 9 KB in size, need no dynamic loader, and start through a single `_start` entry point.
2. **Very short compile times.**
   The compiler has no optimizer, no linker, and no external dependencies. Lexing, parsing, checking, and code generation run in one pass in a few milliseconds.
3. **Precise error messages.**
   Every message has a stable error code, file, line, column, a source marker, and a concrete fix hint. The type checker collects several independent errors in one run.
4. **Good for AI agents.**
   `nuz check --json` returns machine-readable diagnostics. The language has few, clear rules, no implicit conversions, and no hidden effects. A compact reference is in [docs/LANGUAGE.md](docs/LANGUAGE.md); all error codes are in [docs/DIAGNOSTICS.md](docs/DIAGNOSTICS.md).

## Quick start

Requirements: Linux x86-64, [Blood 0.0.28](https://github.com/anomalyco/blood/releases), and Clang 18 (Blood uses it for the native build).

```sh
export PATH="$HOME/.blood/bin:$PATH"
blood build -o nuz
./nuz version
./nuz run examples/hello.nuz
```

`hello.nuz`:

```nuzzle
fn main() -> i64 {
    println("Hello, Nuzzle!")
    return 0
}
```

Build and run:

```sh
./nuz build examples/hello.nuz -o hello
./hello
# Hello, Nuzzle!
```

`nuz build` writes a file with the source name and no extension to the current directory by default.
Use `-o <path>` to choose the output path.

## Language overview

Nuzzle is small on purpose. This is the full feature set of version 26.1.0.10:

| Area | Support |
| --- | --- |
| Types | `i64`, `u64`, `bool`, `str` |
| Functions | `fn name(a: Type, ...) -> Type { ... }`, recursion, calls before declaration |
| Variables | `let` (immutable), `var` (mutable), block scopes, shadowing |
| Control flow | `if` / `else if` / `else`, `while`, `for i in a..b`, `for i in a..=b`, `break`, `continue`, `return`, blocks `{ ... }` |
| Operators | `+ - * / %`, `== != < <= > >=`, `&& \|\| !`, `& \| ^ ~ << >>`, compound assignments (`+=`, `-=`, ...) |
| Literals | Decimal, `0x`, `0b`, `0o`, `_` separators, `true`, `false`, strings with escapes |
| Built-ins | `print(x)`, `println()`, `println(x)`, `len(text)` |
| Comments | `// ...` and nested `/* ... */` |
| Separators | Line breaks or optional `;` |

Exact grammar, precedence, and semantics: [docs/LANGUAGE.md](docs/LANGUAGE.md).

### Example

```nuzzle
fn fib(n: i64) -> i64 {
    if n < 2 {
        return n
    }
    return fib(n - 1) + fib(n - 2)
}

fn main() -> i64 {
    var total = 0
    for i in 1..=10 {
        total += i
    }
    println(total)          // 55
    println(fib(25))        // 75025
    return 0
}
```

More examples: [examples/hello.nuz](examples/hello.nuz), [examples/fib.nuz](examples/fib.nuz), [examples/fizzbuzz.nuzzle](examples/fizzbuzz.nuzzle), [examples/primes.nuz](examples/primes.nuz), [examples/collatz.nuz](examples/collatz.nuz).

## Command line

```text
nuz <command> [options] <file.nuz|file.nuzzle> [-- program-args]

check     Lex, parse, and type-check a source file
build     Emit a static x86-64 ELF executable
run       Compile and run immediately (temporary file under /tmp)
version   Print version information
help      Show help

-o, --output <path>   Output path for build
    --json            Machine-readable diagnostics on stdout
-h, --help            Show help
```

Exit codes of `nuz`:

| Code | Meaning |
| --- | --- |
| `0` | Success |
| `1` | Lexer, syntax, or semantic error; I/O error; or the program's exit code from `run` |
| `2` | Bad invocation: unknown command, missing file, wrong extension, unknown option |
| `99` | Runtime error of a Nuzzle program (division by zero, overflow in `MIN / -1` or `MIN % -1`) |

On a compile error, **no** binary is written.

## Diagnostics

Human-readable output (stderr):

```text
error[NUZ3008]: cannot assign to immutable variable `count`
  --> app.nuz:9:5
   |
9 |     count = 20
   |     ^^^^^
   = help: declare it with `var count = ...` instead of `let` to allow changes (declared at line 8)

error[NUZ3003]: undefined function `gret`
  --> app.nuz:11:13
   |
11 |     println(gret("world"))
   |             ^^^^
   = help: did you mean `greet`?
```

Machine-readable output (`nuz check --json`):

```json
{"ok":false,"diagnostics":[{"severity":"error","code":"NUZ3003","message":"undefined function `gret`","line":11,"column":13,"length":4,"hint":"did you mean `greet`?"}]}
```

Properties:

- **Stable codes**: `NUZ1xxx` for the lexer, `NUZ2xxx` for syntax, `NUZ3xxx` for semantics.
- **Several errors per run**: The type checker continues after an error and reports independent problems together. Errors in a broken syntax block do not stop checking of the next function.
- **No cascades**: Lexer errors stop before the parser. Error expressions have an "unknown" type and suppress follow-up errors.
- **Fix suggestions**: Similar variable and function names are found by edit distance (`did you mean ...?`).
- **Return analysis**: Functions with a return type must return on every path; `if`/`else` and blocks are tracked.
- **No silent conversions**: `i64` and `u64` are never converted automatically; only integer literals adapt to the expected type.

Full code list and JSON schema: [docs/DIAGNOSTICS.md](docs/DIAGNOSTICS.md).

## How Nuzzle works

```text
Source (.nuz / .nuzzle)
        |
        v
   Lexer            single pass, tokens with line/column/length
        |
        v
   Parser           recursive descent, flat AST arenas
        |
        v
   Checker          names, types, return paths, slot visibility
        |
        v
   Codegen          x86-64 machine code directly into a byte buffer
        |
        v
   ELF writer       two PT_LOAD segments: RX (header + code) and R (.rodata)
        |
        v
   static ELF64 executable (no linker, no libc)
```

Key points:

- **Direct to machine code.** The code generator writes x86-64 opcodes and patches itself. There is no C or LLVM step and no call to `cc`, `ld`, or `as` when compiling Nuzzle programs.
- **Own runtime in the binary.** `print`, `println`, `len`, string equality, and division error handling are small native helper routines in the generated code. They use direct Linux syscalls (`write`, `exit`) and the standard calling convention internally only.
- **No allocator.** `str` values point to immutable descriptors (`pointer`, `length`) in the `.rodata` segment. There is no heap and no GC.
- **Safe memory image.** Code and data sit in separate, page-aligned segments (RX and R). There are no writable data segments.
- **Written in Blood.** The compiler uses Blood 0.0.28 (`.blood` files, `package.blood`, native binary). Blood is a fast compiled language with ownership checking at compile time.

Project layout:

| File | Purpose |
| --- | --- |
| [src/lexer.blood](src/lexer.blood) | Diagnostic type, token kinds, lexer |
| [src/parser.blood](src/parser.blood) | AST arenas, parser, error recovery per function |
| [src/checker.blood](src/checker.blood) | Name resolution, type checking, return analysis, suggestions |
| [src/codegen.blood](src/codegen.blood) | x86-64 code generation, runtime helpers, ELF64 writer, pipeline |
| [src/main.blood](src/main.blood) | CLI, diagnostic output (text/JSON), file I/O |
| [tests/e2e.sh](tests/e2e.sh) | End-to-end tests: build, run, check error cases |
| [examples/](examples) | Example programs in `.nuz` and `.nuzzle` |

## Performance

Measured in the Freebuff sandbox (Linux x86-64, Blood 0.0.28, Clang 18) with `examples/fib.nuz`, an 80-function program, and a recursive `fib(35)`.
The values are snapshots of this environment, not a general guarantee.

| Measurement | Result |
| --- | --- |
| `nuz check examples/fib.nuz` | Median **0.73 ms** (50 runs, including process start) |
| `nuz build examples/fib.nuz` | Median **1.00 ms** (50 runs, including process start and write) |
| `nuz build` for 80 functions (8.7 KB binary) | Median **1.30 ms** (30 runs) |
| Hello-world binary | **4,640 bytes**, static, no loader |
| Start + run of `hello` | Median **0.152 ms** (150 runs, output discarded) |
| `/bin/true` in the same test | Median **0.501 ms** (150 runs) |
| `fib(35)` = 9,227,465 | **68–82 ms** per run including process start (5 runs) |

Code generation is deliberately simple (stack machine, no register allocation, no optimizer). The strengths are compile time, size, and startup time, not maximum throughput in compute-heavy loops.

## Versioning

Nuzzle uses a four-part version number: **`YY.Major.Minor.Patch`** (for example `26.1.0.10`).
The current version is **26.1.0.10**.

- **Year (`YY`)**: Changes only with the calendar year (2026 -> `26`, 2027 -> `27`). It is context only.
- **Major**: Changes only for very large changes. Ask before changing it.
- **Minor**: Changes for larger updates that add several new things.
- **Patch**: Changes for most updates, including updates that add a few things.

Major and Minor do not change when the year changes. If `26.2.8.45` is the last update of 2026, the next patch in 2027 is `27.2.8.46`.
When a new Minor starts, Patch starts at 10 (`.10`, then `.11`, `.12`, ...), not at `.1`.

Full rules and examples: [docs/VERSIONING.md](docs/VERSIONING.md).

## Limits of version 26.1.0.10

To be clear: Nuzzle is not a complete everyday language yet. It does not have:

- **Platforms:** only Linux on x86-64. No Windows, macOS, ARM, or WebAssembly.
- **Data structures:** no structs, enums, arrays, tuples, generics, traits, or modules. One file holds all functions.
- **Memory:** no heap, no allocation, no dynamic strings, no pointers, no FFI. `str` values are static literals; string concatenation does not exist.
- **More types:** no `i32`/`u32`/`u8`, no floating-point numbers, no user-defined types.
- **I/O:** no stdin reads, no files, no environment variables, or command-line arguments inside a Nuzzle program. Output only through `print`/`println`.
- **Language features:** no closures, lambdas, overloading, methods, `match`, error values (`Result`/`Option`), or constants.
- **Code quality:** no optimizer. Integer arithmetic wraps in two's complement (except division, see below). There is no overflow check for `+`, `-`, `*` and no warnings (for example, unused variables).
- **Safety:** Division by zero and `MIN / -1` or `MIN % -1` stop the program with exit code 99 and a message on stderr. Stack overflow from infinite recursion is not caught.

Natural next steps would be structs and arrays, an allocator with dynamic strings, multi-file modules, more integer types, optimizations (register allocation, constant folding), and more target platforms.

## Tests and development

```sh
export PATH="$HOME/.blood/bin:$HOME/.local/llvm18/usr/bin:$PATH"

blood check        # Type-check the compiler
blood lint         # 0 findings
blood test         # Unit tests (lexer, parser, checker, codegen, CLI helpers)
blood build -o nuz # Build the compiler binary
bash tests/e2e.sh  # End-to-end tests (39 checks)
```

The end-to-end test builds the examples, runs them, and checks among other things:

- static ELF without `INTERP`, size below 20 KB,
- recursion, loops, `break`/`continue`, scope shadowing,
- `i64`/`u64` arithmetic, shifts, string equality, exit codes,
- text segments larger than 4 KB,
- runtime errors with exit code 99,
- text and JSON diagnostics, multiple errors, `did you mean`, no binary on error,
- CLI exit codes.
