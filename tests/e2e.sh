#!/usr/bin/env bash
# End-to-end checks for the Nuzzle compiler. Run `blood build -o nuz` first.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NUZ="$ROOT/nuz"
TMP="$(mktemp -d /tmp/nuzzle-e2e.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0

ok() {
    pass=$((pass + 1))
    printf 'ok   %s\n' "$1"
}

bad() {
    fail=$((fail + 1))
    printf 'FAIL %s\n' "$1"
}

check_eq() {
    local name="$1" got="$2" want="$3"
    if [ "$got" = "$want" ]; then
        ok "$name"
    else
        bad "$name"
        printf '  want: %q\n  got:  %q\n' "$want" "$got"
    fi
}

contains() {
    case "$1" in
        *"$2"*) return 0 ;;
        *) return 1 ;;
    esac
}

if [ ! -x "$NUZ" ]; then
    echo "missing $NUZ; run: blood build -o nuz" >&2
    exit 2
fi

cd "$ROOT"

# 1. Hello world: build, static ELF shape, run.
if "$NUZ" build examples/hello.nuz -o "$TMP/hello" > "$TMP/hello.build" 2> "$TMP/hello.err"; then
    ok "build hello.nuz"
else
    bad "build hello.nuz"
fi
check_eq "hello stdout" "$("$TMP/hello")" "Hello, Nuzzle!"
if file "$TMP/hello" | grep -q 'ELF 64-bit LSB executable, x86-64'; then
    ok "hello is an x86-64 ELF executable"
else
    bad "hello is an x86-64 ELF executable"
fi
if readelf -l "$TMP/hello" | grep -q 'INTERP'; then
    bad "hello has no dynamic loader (INTERP)"
else
    ok "hello has no dynamic loader (INTERP)"
fi
hello_size=$(wc -c < "$TMP/hello")
if [ "$hello_size" -lt 20000 ]; then
    ok "hello binary is small ($hello_size bytes)"
else
    bad "hello binary is small ($hello_size bytes)"
fi

# 2. Recursion.
check_eq "fib(25) output" "$("$NUZ" run examples/fib.nuz)" "fib(25) =
75025"

# 3. Long extension .nuzzle and nesting.
fizz=$("$NUZ" run examples/fizzbuzz.nuzzle)
check_eq "fizzbuzz line count" "$(printf '%s\n' "$fizz" | wc -l | tr -d ' ')" "30"
first_three=$(printf '%s\n' "$fizz" | sed -n '1,3p' | tr '\n' ',')
check_eq "fizzbuzz first lines" "$first_three" "1,2,Fizz,"
fizzbuzz_count=$(printf '%s\n' "$fizz" | grep -c '^FizzBuzz$')
check_eq "fizzbuzz FizzBuzz count" "$fizzbuzz_count" "2"

# 4. Functions returning bool, loops, break/continue.
primes=$("$NUZ" run examples/primes.nuz)
check_eq "primes list" "$(printf '%s\n' "$primes" | sed -n '1p')" "2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97 "
check_eq "prime count" "$(printf '%s\n' "$primes" | sed -n '2p')" "25"

# 5. While loops and integer arithmetic.
collatz=$("$NUZ" run examples/collatz.nuz)
check_eq "collatz(7) steps" "$(printf '%s\n' "$collatz" | sed -n '7p')" "7: 16"

# 6. Exit codes from main (u64 / i64 return value).
printf 'fn main() -> u64 { println("bye") return 255 }\n' > "$TMP/exit64.nuzzle"
"$NUZ" run "$TMP/exit64.nuzzle" > "$TMP/exit64.out"
check_eq "u64 main exit code" "$?" "255"
check_eq "u64 main stdout" "$(cat "$TMP/exit64.out")" "bye"

# 7. Language features that are easy to get wrong in a code generator.
cat > "$TMP/features.nuz" <<'EOF'
fn sum8(a: i64, b: i64, c: i64, d: i64, e: i64, f: i64, g: i64, h: i64) -> i64 {
    return a + b + c + d + e + f + g + h
}
fn inc(x: i64) -> i64 { x = x + 1 return x }
fn main() -> i64 {
    println(sum8(1, 2, 3, 4, 5, 6, 7, inc(7)))
    let u: u64 = 18446744073709551615
    println(u / 2)
    println(u % 10)
    println(-7 / 2)
    println(-7 % 2)
    println(-8 >> 1)
    let high: u64 = 9223372036854775808
    println(high >> 63)
    println("abc" == "abc")
    println("abc" != "ab")
    println(len("héllo"))
    println(!false && 3 < 5)
    var total = 0
    for i in 1..=10 {
        if i == 4 { continue }
        if i == 8 { break }
        total += i
    }
    println(total)
    let x = 5
    { let x = 99 println(x) }
    println(x)
    println(-9223372036854775808)
    return 0
}
EOF
want_features="36
9223372036854775807
5
-3
-1
-4
1
true
true
6
true
24
99
5
-9223372036854775808"
check_eq "arithmetic, strings, scopes, loops" "$("$NUZ" run "$TMP/features.nuz")" "$want_features"

# 8. Multi-page text segment (> 4 KiB of code) still links and runs.
python3 - "$TMP/big.nuz" <<'PY'
import sys
lines = [f"fn f{i}(x: i64) -> i64 {{ return x + {i} }}\n" for i in range(1, 81)]
lines.append("fn main() -> i64 {\n    var total = 0\n")
lines += [f"    total += f{i}({i})\n" for i in range(1, 81)]
lines.append("    println(total)\n    return 0\n}\n")
open(sys.argv[1], "w").write("".join(lines))
PY
"$NUZ" build "$TMP/big.nuz" -o "$TMP/big" > /dev/null
check_eq "multi-page program output" "$("$TMP/big")" "6480"

# 8b. An inclusive u64 range ending at u64::MAX must stop instead of wrapping.
cat > "$TMP/maxloop.nuz" <<'EOF'
fn main() -> i64 {
    let lo: u64 = 18446744073709551613
    let hi: u64 = 18446744073709551615
    for i in lo..=hi {
        print(i)
        print(" ")
    }
    println()
    let neg: i64 = -3
    let pos: i64 = 2
    var count = 0
    for i in neg..=pos { count += 1 }
    println(count)
    return 0
}
EOF
check_eq "inclusive u64 range at the maximum terminates" "$("$NUZ" run "$TMP/maxloop.nuz")" "18446744073709551613 18446744073709551614 18446744073709551615 
6"

# 9. Runtime traps report on stderr and exit 99.
printf 'fn main() -> i64 { println(1 / 0) return 0 }\n' > "$TMP/divzero.nuz"
"$NUZ" run "$TMP/divzero.nuz" > "$TMP/dz.out" 2> "$TMP/dz.err"
check_eq "division by zero exit code" "$?" "99"
if contains "$(cat "$TMP/dz.err")" "division by zero"; then
    ok "division by zero message"
else
    bad "division by zero message"
fi
printf 'fn main() -> i64 { let m = -9223372036854775808 println(m / -1) return 0 }\n' > "$TMP/divover.nuz"
"$NUZ" run "$TMP/divover.nuz" > /dev/null 2> "$TMP/do.err"
check_eq "signed division overflow exit code" "$?" "99"
if contains "$(cat "$TMP/do.err")" "overflow"; then
    ok "signed division overflow message"
else
    bad "signed division overflow message"
fi

# 10. Diagnostics: spans, codes, hints, JSON, non-zero exit, no binary on error.
cat > "$TMP/bad.nuz" <<'EOF'
fn greet(name: str) -> str {
    let message = "hi"
    message = name
    return 42
}
fn main() -> i64 {
    let count = 10
    count = 20
    println(gret("world"))
    for i in 0..true { println(i) }
    break
    return 0
}
EOF
"$NUZ" check "$TMP/bad.nuz" > "$TMP/bad.out" 2> "$TMP/bad.err"
check_eq "semantic errors exit code" "$?" "1"
if contains "$(cat "$TMP/bad.err")" "error[NUZ3008]: cannot assign to immutable variable \`message\`"; then
    ok "immutable assignment diagnostic"
else
    bad "immutable assignment diagnostic"
fi
if contains "$(cat "$TMP/bad.err")" "did you mean \`greet\`?"; then
    ok "did-you-mean hint"
else
    bad "did-you-mean hint"
fi
if contains "$(cat "$TMP/bad.err")" "6 errors found; no binary was written"; then
    ok "multiple errors reported together"
else
    bad "multiple errors reported together"
    cat "$TMP/bad.err"
fi
"$NUZ" check --json "$TMP/bad.nuz" > "$TMP/bad.json"
check_eq "JSON error exit code" "$?" "1"
if python3 - "$TMP/bad.json" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
assert doc["ok"] is False
assert len(doc["diagnostics"]) == 6
codes = [d["code"] for d in doc["diagnostics"]]
assert "NUZ3008" in codes and "NUZ3003" in codes and "NUZ3013" in codes and "NUZ3010" in codes
for d in doc["diagnostics"]:
    assert set(d) == {"severity", "code", "message", "line", "column", "length", "hint"}
    assert d["line"] >= 1 and d["column"] >= 1
PY
then
    ok "JSON diagnostics schema"
else
    bad "JSON diagnostics schema"
fi
"$NUZ" build "$TMP/bad.nuz" -o "$TMP/should-not-exist" > /dev/null 2> /dev/null
check_eq "failed build exit code" "$?" "1"
if [ ! -e "$TMP/should-not-exist" ]; then
    ok "failed build writes no binary"
else
    bad "failed build writes no binary"
fi
"$NUZ" check --json examples/hello.nuz > "$TMP/good.json"
check_eq "JSON success exit code" "$?" "0"
check_eq "JSON success body" "$(cat "$TMP/good.json")" '{"ok":true,"diagnostics":[]}'

# 11. Lexer and parser errors.
printf 'fn main() { let s = "oops }\n' > "$TMP/lex.nuz"
"$NUZ" check "$TMP/lex.nuz" > /dev/null 2> "$TMP/lex.err"
check_eq "lexer error exit code" "$?" "1"
if contains "$(cat "$TMP/lex.err")" "error[NUZ1001]: unterminated string literal" && ! grep -q 'NUZ2000' "$TMP/lex.err"; then
    ok "lexer error stops before parsing"
else
    bad "lexer error stops before parsing"
fi
printf 'fn broken(a: i64 -> i64 { return a }\nfn ok() -> i64 { return 1 }\n' > "$TMP/syntax.nuz"
"$NUZ" check "$TMP/syntax.nuz" > /dev/null 2> "$TMP/syntax.err"
check_eq "syntax error exit code" "$?" "1"
if contains "$(cat "$TMP/syntax.err")" "error[NUZ2000]" && contains "$(cat "$TMP/syntax.err")" "1 error found"; then
    ok "syntax diagnostic has a single focused error"
else
    bad "syntax diagnostic has a single focused error"
fi

# 12. CLI contract.
"$NUZ" version | grep -qF 'nuzzle 26.1.0.10 (x86-64 linux' && ok "version command" || bad "version command"
"$NUZ" check README.txt > /dev/null 2> "$TMP/ext.err"
check_eq "wrong extension exit code" "$?" "2"
if contains "$(cat "$TMP/ext.err")" ".nuz" && contains "$(cat "$TMP/ext.err")" ".nuzzle"; then
    ok "extension error names both extensions"
else
    bad "extension error names both extensions"
fi
"$NUZ" frobnicate > /dev/null 2> "$TMP/unknown.err"
check_eq "unknown command exit code" "$?" "2"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
