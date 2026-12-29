#!/usr/bin/env bash
# Tests for the parts of bin/pocket: no source file reaches 45,000 bytes, and a checkout whose part is missing, unreadable or
# broken ends at once with exit 2 and one line naming the part. Bash 3.2 compatible. Run with: bash tests/unit-parts.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d /tmp/pocket.XXXXXX) || exit 1
T=$(cd -P "$T" && pwd) || exit 1; trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
limit=45000
# oversize <tree>: the files in bin/, bin/pocket.d/ and lib/ of <tree> that are $limit bytes or more, one per line
oversize() {
  local f
  for f in "$1"/bin/* "$1"/bin/pocket.d/* "$1"/lib/*; do
    [ -f "$f" ] || continue
    [ "$(wc -c < "$f" | tr -d ' ')" -lt "$limit" ] || echo "${f#"$1"/}"
  done
}

# the size guard: today's tree passes it, and a file of 45,000 bytes in any of the three folders fails it
check "no file in bin/, bin/pocket.d/ or lib/ reaches $limit bytes" "$(oversize "$root" | tr '\n' ' ')" ""
S=$T/size; mkdir -p "$S/bin/pocket.d" "$S/lib"
head -c $((limit - 1)) /dev/zero > "$S/bin/pocket.d/a.sh"
check "a file of $((limit - 1)) bytes passes the guard" "$(oversize "$S")" ""
for dir in bin bin/pocket.d lib; do
  head -c "$limit" /dev/zero > "$S/$dir/big.sh"
  check "a file of $limit bytes in $dir fails the guard" "$(oversize "$S")" "$dir/big.sh"
  rm -f "$S/$dir/big.sh"
done

# a checkout with a part gone wrong: exit 2 and one line that names the file
parts=; for f in "$root"/bin/pocket.d/*.sh; do if [ -e "$f" ] && [ "${f##*/}" != assemble.sh ]; then parts="$parts${f##*/} "; fi; done
check "bin/pocket.d holds parts" "$([ -n "$parts" ] && echo yes)" yes
C=$T/checkout
fresh() { rm -rf "$C"; mkdir -p "$C"; cp -R "$root/bin" "$root/lib" "$root/VERSION" "$C/"; }
# run <what>: pocket version from the copy, with a bare environment; prints "<exit> <stderr lines> <names the part>"
run() {
  local out rc
  out=$(cd "$C" && env -i HOME="$T/home" PATH=/usr/bin:/bin bin/pocket version 2>&1 >/dev/null); rc=$?
  echo "$rc $(printf '%s\n' "$out" | grep -c .) $(grep -c -F -e "$1" <<<"$out")"
}
mkdir -p "$T/home"
for part in $parts; do
  fresh; rm -f "$C/bin/pocket.d/$part"
  check "$part missing: exit 2, one line naming it" "$(run "$part")" "2 1 1"
  fresh; : > "$C/bin/pocket.d/$part"; chmod 000 "$C/bin/pocket.d/$part"
  [ "$(id -u)" = 0 ] || check "$part unreadable: exit 2, one line naming it" "$(run "$part")" "2 1 1"
  fresh; printf 'if then fi (\n' > "$C/bin/pocket.d/$part"
  check "$part with a syntax error: exit 2, one line naming it" "$(run "$part")" "2 1 1"
done
# run through a symlink, from another folder, with a bare PATH: the parts are found beside the script's real path
L=$T/link; rm -rf "$L"; mkdir -p "$L/bin" "$T/elsewhere"; cp "$root/VERSION" "$L/VERSION"
linked() {  # <part-or-nothing>: pocket version through the link; "<exit> <stderr lines> <names the part>"
  local out rc
  out=$(cd "$T/elsewhere" && env -i HOME="$T/home" PATH=/usr/bin:/bin "$L/bin/pocket" version 2>&1 >/dev/null); rc=$?
  echo "$rc $(printf '%s\n' "$out" | grep -c .) $(grep -c -F -e "${1:-pocket}" <<<"$out")"
}
fresh; ln -s "$C/bin/pocket" "$L/bin/pocket"
check "through a symlink from another folder: version works" "$(cd "$T/elsewhere" && env -i HOME="$T/home" PATH=/usr/bin:/bin "$L/bin/pocket" version 2>&1)" "pocket $(cat "$root/VERSION")"
part=${parts%% *}
check "through a symlink: a missing part still gives exit 2 and one line naming it" "$(rm -f "$C/bin/pocket.d/$part"; linked "$part")" "2 1 1"
fresh
check "the checkout as it is: version runs" "$(cd "$C" && env -i HOME="$T/home" PATH=/usr/bin:/bin bin/pocket version 2>&1 | cut -c1-7)" "pocket "
exit $fail
