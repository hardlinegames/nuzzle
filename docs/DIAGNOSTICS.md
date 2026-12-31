# Nuzzle Diagnostics Reference

Nuzzle diagnostics are designed to be read by both people and automated agents. Every diagnostic has a stable code, an exact source location, a single clear message, and a concrete fix hint when one is known.

## Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Success. |
| `1` | Compilation failed, input/output failed, or (for `nuz run`) the Nuzzle program returned 1. |
| `2` | CLI misuse: unknown command or option, missing input file, wrong file extension, invalid flag combination, or extra arguments. |
| `99` | Runtime trap of a compiled Nuzzle program: division by zero or integer overflow in division. Also returned by `nuz run` for such programs. |

For `nuz run`, the compiled program's exit code is returned unchanged. `nuz build` and `nuz check` return `1` when the front end rejects the program, even if some diagnostic codes are lexical or syntactic. A failed build never creates or overwrites the target file.

## Human-readable format

Failures are written to stderr. Each diagnostic has this shape:

```text
error[CODE]: message
  --> path:line:column
   |
line | source text of that line
   |     ^^^^^
   = help: hint (omitted when there is no useful hint)
```

- `line` and `column` are 1-based. `column` counts bytes from the start of the line.
- The carets underline `length` bytes starting at the reported column.
- Multiple diagnostics are separated by one blank line.
- After the last diagnostic, a summary line reports how many errors were found. No binary is written when any error exists.
- Lexical errors stop processing before parsing. A syntax error aborts the current function and parsing resumes at the next top-level `fn`, so later functions can still be checked for syntax errors. If there is any syntax error, semantic checking is skipped for that run. If all functions parse, semantic checking reports all independent errors it finds.

## JSON format

`nuz check --json <file>` and `nuz build --json <file>` write a single JSON object to stdout. `nuz run --json` writes the same object when compilation fails; when compilation succeeds, the program runs normally and its stdout is not modified.

```json
{
  "ok": false,
  "diagnostics": [
    {
      "severity": "error",
      "code": "NUZ3003",
      "message": "undefined function `gret`",
      "line": 14,
      "column": 13,
      "length": 4,
      "hint": "did you mean `greet`?"
    }
  ]
}
```

Fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `ok` | boolean | `true` only when there are no diagnostics. |
| `diagnostics` | array | Always present; empty when `ok` is `true`. |
| `severity` | string | Always `"error"` in version 26.1.0.10. |
| `code` | string | Stable code (`NUZ` + four digits). |
| `message` | string | Human-readable message. Backticks quote identifiers and keywords. |
| `line` | integer ≥ 1 | 1-based line. |
| `column` | integer ≥ 1 | 1-based byte column. |
| `length` | integer ≥ 0 | Length of the marked span in bytes. |
| `hint` | string | Suggested fix; may be `""`. |

On success, `nuz check --json` prints exactly:

```json
{"ok":true,"diagnostics":[]}
```

On successful `nuz build --json`, two extra fields are present:

```json
{"ok":true,"diagnostics":[],"output":"hello","bytes":4640}
```

JSON strings are escaped for `"`, `\`, newline, carriage return, tab, and other control characters (`\u00XX`). Non-ASCII UTF-8 passes through unchanged.

## Error codes

### Lexical errors (`NUZ1xxx`)

| Code | Message | Typical cause / fix |
| --- | --- | --- |
| `NUZ1001` | unterminated string literal | Missing closing `"` before the line ends. Add the closing quote. |
| `NUZ1002` | unknown escape sequence `\X` in string literal | Only `\n`, `\r`, `\t`, `\0`, `\\`, and `\"` are supported. |
| `NUZ1003` | unexpected character `c` | Character is not part of Nuzzle syntax. In version 26.1.0.10 this includes `.` outside `..`/`..=` (no floats) and stray characters. |
| `NUZ1004` | invalid integer literal | No digits after `0x`/`0b`/`0o`, invalid digit, or value above 18446744073709551615. |
| `NUZ1005` | unterminated block comment | A `/*` was not closed by enough `*/` pairs. |

### Syntax errors (`NUZ2xxx`)

| Code | Meaning |
| --- | --- |
| `NUZ2000` | General syntax error. The message names what was expected and what was found. Examples: missing `)` in a parameter list or call, missing `=` after `let`, missing `{`, missing closing `}` at EOF, a statement starting with an unexpected token, a non-`fn` item at top level, or a missing expression. Each message includes a specific hint. |

Only the first syntax error inside a function is kept; the parser then skips to the next top-level `fn`. Functions before and after the broken one are still parsed.

### Semantic errors (`NUZ3xxx`)

| Code | Meaning | Example and usual fix |
| --- | --- | --- |
| `NUZ3001` | Duplicate definition | Variable already declared in the same scope; duplicate function name; function shadows a built-in. Rename one definition. Hint names the earlier line for duplicate variables. |
| `NUZ3002` | Undefined name | Unknown variable in an expression or on the left of an assignment. Hint suggests a close local variable ("did you mean ...?"), notes when the name is a function, or tells you to declare it. |
| `NUZ3003` | Undefined function | Call to an unknown function. Hint suggests close function names or built-ins via edit distance. |
| `NUZ3004` | Wrong argument count | Built-in or user function called with the wrong number of arguments. Also used for `print()` with no argument. |
| `NUZ3005` | Type mismatch | Initializer, argument, return value, assignment, or operand types do not match. Includes mixing `i64` and `u64`, and assigning an integer literal to a `bool` or `str`. |
| `NUZ3006` | Condition is not `bool` | `if`/`while` condition has another type. Use an explicit comparison such as `n != 0`. |
| `NUZ3007` | Invalid operator use | Arithmetic/bitwise operator on non-integers (including string `+`), logical operator on non-`bool`, unary operator on the wrong type, or ordering comparison involving non-integers. Hint is specialized for string operands. |
| `NUZ3008` | Assignment to immutable variable | `let` variable or loop variable assigned. Declare it with `var` to allow changes. Hint names the declaration line. |
| `NUZ3009` | Compound assignment on non-integer | `+=`, `-=`, etc. on `bool` or `str`. Compound assignments work only on `i64` and `u64`. |
| `NUZ3010` | `break` outside a loop | Move it into a `while` or `for` body, or remove it. |
| `NUZ3011` | Missing return on some path | A non-`void` function has a path that falls off the end. Add a final `return`, or make every `if`/`else` branch return. |
| `NUZ3012` | Invalid `return` | Missing return value in a non-`void` function, a value in a `void` function, or wrong return type. |
| `NUZ3013` | Invalid `for` range bounds | Bounds are not both integers of the same type (for example `0..flag` with `flag: bool`, or `0..u` where one side is forced to `i64` and the other to `u64`). |
| `NUZ3015` | Unknown type | Type annotation is not `i64`, `u64`, `bool`, or `str` (in a parameter, return type, or `let`/`var` annotation). |
| `NUZ3017` | Invalid built-in argument type | `print`/`println` on `void`, or `len` on a non-`str` value (including an integer literal). |
| `NUZ3020` | `continue` outside a loop | Move it into a `while` or `for` body, or remove it. |
| `NUZ3021` | Missing `fn main` | Add `fn main() -> i64 { return 0 }` (or a `void` main). Reported at line 1, column 1. |
| `NUZ3022` | `main` has parameters | `main` must be declared with `()`. |
| `NUZ3023` | Invalid `main` return type | `main` must return nothing, `i64`, or `u64`. |

### Suggestion algorithm

"Did you mean ...?" suggestions use Levenshtein edit distance over the name table:

- names of length 1–3: maximum distance 1
- names of length 4–6: maximum distance 2
- names of length 7 or more: maximum distance 3

For undefined functions, the suggestion pool contains all user functions plus `print`, `println`, and `len`. For undefined variables, it contains locals visible so far. If no candidate is close enough, the hint gives a generic declaration instruction instead.

## Worked examples

### Immutable assignment

```nuzzle
fn main() -> i64 {
    let count = 10
    count = 20
    return count
}
```

```json
{"ok":false,"diagnostics":[{"severity":"error","code":"NUZ3008","message":"cannot assign to immutable variable `count`","line":3,"column":5,"length":5,"hint":"declare it with `var count = ...` instead of `let` to allow changes (declared at line 2)"}]}
```

### Missing return on one branch

```nuzzle
fn sign(x: i64) -> i64 {
    if x > 0 { return 1 }
}
fn main() -> i64 { return sign(3) }
```

Reports `NUZ3011` at `sign` (1:4), because the `false` branch falls through. Adding `else { return -1 }` or a final `return 0` fixes it.

### String concatenation attempt

```nuzzle
fn main() -> i64 {
    let s = "a" + "b"
    return 0
}
```

```json
{"ok":false,"diagnostics":[{"severity":"error","code":"NUZ3007","message":"operator `+` cannot be applied to `str` and `str`","line":2,"column":17,"length":1,"hint":"strings cannot be joined with an operator; print or compare the pieces separately"}]}
```

### Division by zero at runtime

```nuzzle
fn main() -> i64 { println(1 / 0) return 0 }
```

The compiler accepts the program. Running it writes `Nuzzle runtime error: division by zero` to stderr and exits with status 99. `nuz run` returns 99 as well.
