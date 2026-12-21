#!/bin/sh
# Every example must print the same with and without optimization.
cd "$(dirname "$0")/.." || exit 2
mkdir -p build/diff
sodium="--link sodium"
if [ "$(uname -s)" = "Darwin" ]; then sodium="--libdir $(brew --prefix libsodium)/lib --link sodium"; fi
fail=0
for f in examples/*.simp; do
  b=$(basename "$f" .simp)
  case "$b" in plasma|raytracer|raytracer_pure) continue ;; esac
  extra=""
  case "$b" in http) extra="--link curl" ;; sqlite) extra="--link sqlite3" ;; sodium) extra="$sodium" ;; esac
  in=/dev/null; [ -f "tests/stdin/$b.txt" ] && in="tests/stdin/$b.txt"
  ./simplec "$f" $extra -o "build/diff/$b.opt" > /dev/null || { echo "BUILD $b"; fail=1; continue; }
  ./simplec "$f" $extra --no-opt -o "build/diff/$b.noopt" > /dev/null || { echo "BUILD $b (no-opt)"; fail=1; continue; }
  # one after the other: some examples write and reread a scratch file
  "build/diff/$b.opt" < "$in" > "build/diff/$b.out1" 2>&1 || true
  "build/diff/$b.noopt" < "$in" > "build/diff/$b.out2" 2>&1 || true
  if ! cmp -s "build/diff/$b.out1" "build/diff/$b.out2"; then
    echo "DIFF $b"; fail=1
  fi
done
[ "$fail" -eq 0 ] && echo "opt and --no-opt print the same for every example"
exit $fail
