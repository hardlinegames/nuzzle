# Nuzzle Language Reference (v26.1.0.10)

This document is the precise reference for the language accepted by `nuz` 26.1.0.10.
Nuzzle source files use the extension `.nuz` or `.nuzzle`; both are identical.

## 1. Lexical structure

- The source is UTF-8 text. String literals may contain any UTF-8 bytes; identifiers are ASCII.
- Whitespace (space, tab, CR, LF) separates tokens and is otherwise ignored.
- Statements end at a line break, at `}`, or at an optional `;`. Semicolons are optional separators; multiple statements may appear on one line.
- Comments: `//` to the end of the line, and `/* ... */` (nestable). An unterminated block comment is `NUZ1005`.
- Identifiers: `[A-Za-z_][A-Za-z0-9_]*`.
- Keywords: `fn`, `let`, `var`, `if`, `else`, `while`, `for`, `in`, `break`, `continue`, `return`, `true`, `false`, and the type names `i64`, `u64`, `bool`, `str`.
- Integer literals:
  - decimal: `42`, `1_000_000`
  - hexadecimal: `0xFF_FF`
  - binary: `0b1010_0101`
  - octal: `0o777`
  - `_` may appear between digits. Values must fit in 64 bits (`0..=18446744073709551615`). There are no negative literals; `-` is a unary operator.
- String literals: `"..."` on one line. Supported escapes: `\n`, `\r`, `\t`, `\0`, `\\`, `\"`. Any other escape is `NUZ1002`; a missing closing quote is `NUZ1001`.
- Operators and punctuation: `( ) { } , : -> = + - * / % == != < <= > >= && || ! & | ^ ~ << >> .. ..= += -= *= /= %= &= |= ^= <<= >>= ;`.

## 2. Grammar

```ebnf
program      = { function } EOF ;
function     = "fn" IDENT "(" [ param { "," param } [ "," ] ] ")" [ "->" type ] block ;
param        = IDENT ":" type ;
type         = "i64" | "u64" | "bool" | "str" ;

block        = "{" { statement [ ";" ] } "}" ;
statement    = let_stmt | assign_stmt | if_stmt | while_stmt | for_stmt
             | "break" | "continue" | return_stmt | block | expr_stmt ;

let_stmt     = ("let" | "var") IDENT [ ":" type ] "=" expr ;
assign_stmt  = IDENT assign_op expr ;
assign_op    = "=" | "+=" | "-=" | "*=" | "/=" | "%=" | "&=" | "|=" | "^=" | "<<=" | ">>=" ;
if_stmt      = "if" expr block { "else" "if" expr block } [ "else" block ] ;
while_stmt   = "while" expr block ;
for_stmt     = "for" IDENT "in" expr (".." | "..=") expr block ;
return_stmt  = "return" [ expr ] ;
expr_stmt    = expr ;                 (* expressions starting with an identifier: calls and names *)

expr         = or_expr ;
or_expr      = and_expr { "||" and_expr } ;
and_expr     = bitor_expr { "&&" bitor_expr } ;
bitor_expr   = bitxor_expr { "|" bitxor_expr } ;
bitxor_expr  = bitand_expr { "^" bitand_expr } ;
bitand_expr  = equality { "&" equality } ;
equality     = comparison { ("==" | "!=") comparison } ;
comparison   = shift { ("<" | "<=" | ">" | ">=") shift } ;
shift        = additive { ("<<" | ">>") additive } ;
additive     = multiplicative { ("+" | "-") multiplicative } ;
multiplicative = unary { ("*" | "/" | "%") unary } ;
unary        = ("-" | "!" | "~") unary | primary ;
primary      = INT | "true" | "false" | STRING | IDENT
             | IDENT "(" [ expr { "," expr } [ "," ] ] ")"
             | "(" expr ")" ;
```

`return` without an expression is recognized when the next token is `}`, `;`, end of file, or the start of another statement (`let`, `var`, `if`, `while`, `for`, `break`, `continue`, `return`).

## 3. Types and values

| Type | Representation | Values |
| --- | --- | --- |
| `i64` | 64-bit two's complement | -9223372036854775808 .. 9223372036854775807 |
| `u64` | 64-bit unsigned | 0 .. 18446744073709551615 |
| `bool` | 64-bit word, canonical 0 or 1 | `true`, `false` |
| `str` | 64-bit pointer to a static descriptor `{ byte* ptr, u64 len }` | string literals |

All runtime values occupy one 64-bit stack slot in the current implementation. A function without `-> type` returns `void`; `void` is not a first-class type and cannot be stored or printed.

### Integer literal typing

An integer literal has no fixed type of its own. It adopts the integer type required by its context:

- annotated variable: `let n: u64 = 1`
- the other operand: `let n: u64 = 1; let m = n + 2`
- a function parameter: `fn f(n: u64); f(1)`
- a `for` range, comparison, or `return` expression
- if no context fixes the type, the literal becomes `i64`.

An integer literal cannot initialize or be passed where `bool`, `str`, or `void` is expected. There is **no implicit conversion** between `i64` and `u64`; mixing typed values of both types is `NUZ3005`.

### Strings

- A `str` value is a static, immutable byte sequence in `.rodata`. `len(s)` returns the number of **bytes**, not Unicode characters.
- `==` and `!=` compare lengths and bytes. Ordering comparisons are not defined for strings.
- There is no string concatenation and no dynamic string type in version 26.1.0.10. `"a" + "b"` is `NUZ3007`.

## 4. Declarations and scopes

- `let name = expr` declares an immutable binding.
- `var name = expr` declares a mutable binding.
- An optional type annotation forces the binding's type: `let x: i64 = 0`.
- Assigning to a `let` binding is `NUZ3008`. Compound assignments (`+=`, ...) require an `i64` or `u64` variable and are checked like a read followed by a write.
- Function parameters are mutable local variables.
- Every block creates a new scope. A declaration may shadow a name from an outer scope; declaring the same name twice in the same scope is `NUZ3001`.
- A variable must be declared before it is read (`NUZ3002`). There is no definite-assignment analysis for `let`; every binding has an initializer.
- Function bodies execute their statements in order. There are no global variables or top-level statements.

## 5. Functions and the entry point

```nuzzle
fn add(a: i64, b: i64) -> i64 {
    return a + b
}
```

- Functions are declared only at top level. Nested functions, closures, and function values do not exist.
- Functions may call functions declared later in the file (including themselves).
- Duplicate function names and attempts to redefine `print`, `println`, or `len` are `NUZ3001`.
- Arguments are evaluated left to right. There is no limit on the number of parameters in the source; all arguments travel on the stack.
- Every non-`void` function must return on every path (`NUZ3011`). The compiler proves this for `return`, `if`/`else` where all branches return, and standalone blocks. Loops are never assumed to execute, even if their range is non-empty.
- `return` in a `void` function must not have a value (`NUZ3012`); `return` in a non-`void` function must have one.
- `main` is required (`NUZ3021`), takes no parameters (`NUZ3022`), and returns nothing, `i64`, or `u64` (`NUZ3023`). Its return value is passed to `exit(2)`; only the low 8 bits become the process exit status. A `void` `main` exits with 0.

## 6. Statements

### `if` / `else if` / `else`

The condition must be `bool` (`NUZ3006`). Conditions are tested in order; a missing `else` simply falls through. Branches are scopes.

### `while`

Re-evaluates a `bool` condition before each iteration. `break` exits the innermost loop; `continue` jumps to the next condition check.

### `for`

```nuzzle
for i in start..end { ... }     // i = start, ..., end - 1
for i in start..=end { ... }    // i = start, ..., end
```

- Both bounds are evaluated once, `start` first, then `end`.
- The loop variable is a new immutable binding scoped to the loop body. It may shadow an outer variable.
- Bounds must both be integers of the same type after literal adoption, otherwise `NUZ3013`.
- The exclusive loop runs while `i < end` (unsigned or signed as appropriate).
- The inclusive loop runs while `i <= end` and stops after the iteration in which `i == end`, before incrementing. Therefore `for i in 0..=u64max` terminates.
- If `start` is already past `end`, the body does not run.
- `continue` jumps to the increment step; `break` exits the loop.

### `break` / `continue`

Only valid inside a loop (`NUZ3010` / `NUZ3020`). They always refer to the innermost enclosing `while` or `for`.

### Block statement

A standalone `{ ... }` introduces a nested scope. Locals declared inside it disappear at the closing brace.

### Expression statement

A statement that begins with an identifier is parsed as an expression; its value is discarded. In practice this is a function call such as `println(x)` or a bare variable read.

## 7. Built-in functions

| Call | Types | Result | Behavior |
| --- | --- | --- | --- |
| `print(x)` | one argument: `i64`, `u64`, `bool`, or `str` | `void` | Writes the value to stdout without a trailing newline. |
| `println(x)` | same as `print` | `void` | Writes the value followed by `\n`. |
| `println()` | no arguments | `void` | Writes `\n`. |
| `len(s)` | `s: str` | `i64` | Number of bytes in the string. |

- `print()` with zero arguments is `NUZ3004`; `println` accepts zero or one argument.
- Passing `void` or a non-printable value to `print`/`println`, or a non-string to `len`, is `NUZ3017`.
- Integer literals passed to `print`/`println` default to `i64`.
- Built-in names cannot be used as function declarations. A variable may be named `print`, but calls named `print(...)` still resolve to the built-in.

## 8. Operators

Precedence from highest to lowest:

1. Primary, calls, parentheses
2. Unary `-`, `!`, `~`
3. `*`, `/`, `%`
4. `+`, `-`
5. `<<`, `>>`
6. `<`, `<=`, `>`, `>=`
7. `==`, `!=`
8. `&`
9. `^`
10. `|`
11. `&&`
12. `||`

All binary operators are left-associative. Binary operands are evaluated left to right. There is no short-circuiting for bitwise operators; `&&` and `||` do short-circuit.

### Rules

- **Arithmetic and bitwise** (`+ - * / % & | ^ << >>`): both operands must be integers of the same type after literal adoption. The result has that type. Mixing `i64` and `u64` is `NUZ3005`; other types are `NUZ3007`.
- **`+`, `-`, `*`**: wrap modulo 2^64 (two's complement). There is no overflow trap.
- **`/`, `%`**: truncate toward zero; the remainder has the sign of the dividend. A zero divisor traps at runtime with exit code 99. `INT64_MIN / -1` and `INT64_MIN % -1` also trap with exit code 99. Unsigned division uses unsigned `div`.
- **`<<`, `>>`**: the shift count uses its low 6 bits (x86-64 semantics). `>>` is arithmetic for `i64` and logical for `u64`.
- **Unary `-` and `~`**: integer operand; unary `-` wraps on `INT64_MIN`.
- **Unary `!`**: requires `bool`.
- **`==`, `!=`**: operands must have the same type among `i64`, `u64`, `bool`, `str`. Strings compare byte-for-byte. Result is `bool`.
- **`<`, `<=`, `>`, `>=`**: integer operands of the same type. Signedness follows the operand type. Result is `bool`.
- **`&&`, `||`**: both operands must be `bool`; the result is `bool` with value 0 or 1. The right operand is not evaluated when the left operand decides the result.
- **Comparisons do not chain**: `a < b < c` parses as `(a < b) < c` and is a type error.

## 9. Evaluation and runtime model

- Generated programs are static Linux x86-64 ELF64 executables with two loadable segments: `RX` (headers and `.text`) and `R` (`.rodata`). Code starts at virtual address `0x400000 + 0x100`; the ELF entry point is `_start`, which is emitted after the runtime helpers.
- `_start` calls `main` and then invokes Linux syscall 60 (`exit`) with `main`'s return value.
- `print`/`println` use Linux syscall 1 (`write`) and retry short writes. Output is unbuffered.
- Runtime traps write a message to stderr and exit with status 99:
  - `Nuzzle runtime error: division by zero`
  - `Nuzzle runtime error: integer overflow in division`
- There is no heap, no allocator, no garbage collector, no stack protector, no unwinding, and no dynamic linking.
- Each function uses the frame layout `push rbp; mov rbp, rsp; sub rsp, frame; ...`; locals and parameters occupy 8-byte stack slots. Parameters are passed on the machine stack; the return value is in `rax`.
- The compiler performs no optimization beyond emitting short `mov eax, imm32` for small constants. Every expression is lowered directly with temporaries on the machine stack.

## 10. Not supported in 26.1.0.10

- Structs, enums, arrays, tuples, slices, pointers, references, generics, traits, methods, modules, imports
- Closures, lambdas, nested functions, function values
- Floats, `i8`/`i16`/`i32`/`u8`/`u16`/`u32`, characters (use strings)
- Dynamic strings, string concatenation, string interpolation
- Heap allocation, stdin, files, environment variables, program arguments, FFI, inline assembly, threads
- `match`, `loop`, `defer`, error values, exceptions, overloading, constants, global variables
- Platform targets other than Linux x86-64
- Optimizer, debug information, warnings, incremental compilation, multi-file projects

See [DIAGNOSTICS.md](DIAGNOSTICS.md) for all error codes and the JSON format.
