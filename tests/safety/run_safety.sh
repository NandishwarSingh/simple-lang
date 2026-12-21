#!/bin/sh
# Bounds-check elimination must never remove a check that is actually
# needed. Each program here indexes out of range in a way the range
# analysis cannot rule out; every one must still trap at runtime.
cd "$(dirname "$0")/../.." || exit 1
mkdir -p build/safety
fail=0
for f in tests/safety/*.simp; do
    base=$(basename "$f" .simp)
    if ! ./simplec "$f" -o "build/safety/$base" >/dev/null 2>&1; then
        echo "FAIL $base (compile)"
        fail=1
        continue
    fi
    out=$("./build/safety/$base" 2>&1 | tail -1)
    code=$?
    case "$out" in
        *"out of bounds"*) echo "TRAPS $base" ;;
        *) echo "FAIL  $base — expected a bounds trap, got: $out (exit $code)"
           fail=1 ;;
    esac
done

# Per-target extern compile-error checks: wrong-OS calls/refs and invalid tags
# must fail to compile with diagnostics naming both the extern and the OS.
check_reject() {
    label="$1"
    file="$2"
    tgt="$3"
    pat1="$4"
    pat2="$5"
    if [ -n "$tgt" ]; then
        out=$(./simplec "$file" --target "$tgt" --emit-ssa 2>&1)
    else
        out=$(./simplec "$file" --emit-ssa 2>&1)
    fi
    rc=$?
    if [ "$rc" -eq 0 ]; then
        echo "FAIL  $label — unexpectedly compiled"
        fail=1
        return
    fi
    case "$out" in
        *"$pat1"*)
            case "$out" in
                *"$pat2"*) echo "REJECTS $label" ;;
                *) echo "FAIL  $label — missing '$pat2' in: $out"; fail=1 ;;
            esac ;;
        *) echo "FAIL  $label — missing '$pat1' in: $out"; fail=1 ;;
    esac
}

if [ -d tests/safety/target ]; then
    check_reject "target/wrong_os_call" tests/safety/target/wrong_os_call.simp amd64_sysv "clonefile" "macos"
    check_reject "target/wrong_os_linux_on_macos" tests/safety/target/wrong_os_linux_on_macos.simp arm64_apple "ioctl" "linux"
    check_reject "target/bad_os_tag" tests/safety/target/bad_os_tag.simp "" "unknown extern target OS" "windows"
    check_reject "target/addrof_wrong_os" tests/safety/target/addrof_wrong_os.simp amd64_sysv "clonefile" "macos"
fi
exit $fail
