#!/usr/bin/env bash
# Tests for bin/pocket.d/assemble.sh and for install.sh's use of it: the joined file is built only when every part is there,
# and a refusal leaves the installed pocket as it was. Bash 3.2 compatible. Run with: bash tests/unit-assemble.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d /tmp/pocket.XXXXXX) || exit 1
T=$(cd -P "$T" && pwd) || exit 1; trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
sum() { if command -v sha256sum >/dev/null 2>&1; then sha256sum; else shasum -a 256; fi | cut -d' ' -f1; }
C=$T/copy; H=$T/home
fresh() { rm -rf "$C"; mkdir -p "$C"; cp -R "$root/install.sh" "$root/VERSION" "$root/bin" "$root/lib" "$root/assets" "$root/examples" "$C/"; }
# asm: run assemble.sh from the copy; prints "<exit> <bytes on stdout>"
asm() { (cd "$C" && bash bin/pocket.d/assemble.sh > "$T/asm.out" 2> "$T/asm.err"; echo "$? $(wc -c < "$T/asm.out" | tr -d ' ')"); }
# state_sum: one sum over every installed file and its name, so any change under the account shows
state_sum() { (cd "$H" && find . -type f -o -type l | sort | while read -r f; do printf '%s %s\n' "$f" "$(sum < "$f")"; done | sum); }
inst() { (cd "$C" && env -i HOME="$H" PATH="$PATH" bash install.sh > "$T/inst.out" 2>&1; echo $?); }

fresh
parts=; for f in "$C"/bin/pocket.d/*.sh; do [ -e "$f" ] && [ "${f##*/}" != assemble.sh ] && parts="$parts${f##*/} "; done
first=${parts%% *}
check "bin/pocket.d holds assemble.sh and parts" "$([ -f "$C/bin/pocket.d/assemble.sh" ] && [ -n "$parts" ] && echo yes)" yes
check "each part is named on exactly one line of bin/pocket" "$(for p in $parts; do grep -c -F -e "$p" "$C/bin/pocket"; done | sort -u | tr '\n' ' ')" "1 "
good=$(asm)
check "assemble.sh on the whole tree: exit 0 and the joined file on stdout" "${good%% *}:$([ "${good##* }" -gt 100000 ] && echo big)" "0:big"
check "assemble.sh output starts with bin/pocket's own first line" "$(head -1 "$T/asm.out")" "$(head -1 "$C/bin/pocket")"

# every refusal prints nothing on stdout, and says why on stderr
refused() {  # <name>: the copy is broken; assemble.sh and install.sh both refuse and leave the installed pocket alone
  local r; check "$1: assemble.sh is there to refuse" "$([ -f "$C/bin/pocket.d/assemble.sh" ] && [ -n "$first" ] && echo yes)" yes
  r=$(asm)
  check "$1: assemble.sh exits non-zero with nothing on stdout" "$([ "${r%% *}" != 0 ] && echo "refused ${r##* }")" "refused 0"
  check "$1: assemble.sh says why" "$([ -s "$T/asm.err" ] && echo yes)" yes
  check "$1: install.sh refuses" "$([ "$(inst)" != 0 ] && echo refused)" refused
  check "$1: nothing under the account changed" "$(state_sum)" "$before"
}
# the installed pocket of the whole tree, to be left alone by every refusal below
rm -rf "$H"; mkdir -p "$H/.local/bin"
check "install.sh on the whole tree: exit 0" "$(inst)" 0
# install.sh's own sed: the first line (the shebang) goes, and so does the test seam; the version is written in
check "the installed pocket is the assembled file, in the bytes install.sh has always written" "$(tail -n +2 "$H/.local/bin/pocket" | sed "s/^POCKET_VERSION=.*/POCKET_VERSION=/" | sum)" "$(sed '1d; /# BEGIN CHECKOUT TEST SEAM/,/# END CHECKOUT TEST SEAM/d; s/^POCKET_VERSION=.*/POCKET_VERSION=/' "$T/asm.out" | sum)"
# the installed copy is one file: it holds no line that loads a part, has no pocket.d near it, and runs
check "the installed pocket holds no line that loads a part" "$(grep -c '_pocket_part' "$H/.local/bin/pocket")" 0
check "no folder of parts anywhere near the installed pocket" "$(find "$H" -name 'pocket.d' | wc -l | tr -d ' ')" 0
check "the installed pocket runs version with a bare environment" "$(env -i HOME="$H" PATH=/usr/bin:/bin "$H/.local/bin/pocket" version 2>&1)" "pocket $(cat "$C/VERSION")"
before=$(state_sum)
check "the installed account holds no part and no assemble.sh" "$(find "$H" -name 'assemble.sh' -o -name 'pocket.d' | wc -l | tr -d ' ')" 0

fresh; rm -f "$C/bin/pocket.d/$first";           refused "a part missing"
fresh; chmod 000 "$C/bin/pocket.d/$first";       [ "$(id -u)" = 0 ] || refused "a part unreadable"
fresh; : > "$C/bin/pocket.d/$first";             refused "a part empty"
fresh; printf 'x=1' >> "$C/bin/pocket.d/$first"; refused "a part with no final newline"
fresh; printf 'x=1\n' > "$C/bin/pocket.d/extra.sh"; refused "a part no line of bin/pocket names"
fresh; sed -i.bak "/$first/d" "$C/bin/pocket" && rm -f "$C/bin/pocket.bak"; refused "a line of bin/pocket dropped, its part never named"
fresh; ln=$(grep -F -e "$first" "$C/bin/pocket"); printf '%s\n' "$ln" >> "$C/bin/pocket"; refused "a part named twice"

# a fresh account: a refusal writes nothing at all
fresh; rm -f "$C/bin/pocket.d/$first"; rm -rf "$H"; mkdir -p "$H"
check "a refusal on a fresh account: install.sh refuses" "$([ "$(inst)" != 0 ] && echo refused)" refused
check "a refusal on a fresh account: nothing written under HOME" "$(find "$H" | wc -l | tr -d ' ')" 1

# tests/helpers/assembled.bash: what a test reads as pocket's whole source is built afresh and never trusted on a name alone
. "$root/tests/helpers/assembled.bash"
fresh; AR=$T/asm-root; export POCKET_ASSEMBLED_ROOT=$AR
want=$(cd "$C" && bash bin/pocket.d/assemble.sh | sum)
p1=$(assembled_pocket "$C/bin/pocket"); rc=$?
check "the helper builds the joined file in the root it was given" "$rc:$([ "${p1#"$AR"/}" != "$p1" ] && echo under)" "0:under"
check "the helper's root is mode 700" "$(find "$AR" -maxdepth 0 -type d -perm 700 | wc -l | tr -d ' ')" 1
check "the helper's file is the joined file" "$(sum < "$p1")" "$want"
# a wrong executable under the right name is not used
printf '#!/bin/sh\n' > "$p1"; chmod 755 "$p1"
p2=$(assembled_pocket "$C/bin/pocket")
check "a wrong file under the right key is not used" "$(sum < "$p2")" "$want"
# a copy in use stays when another copy is built, however old its folder was
touch -t 202001010000 "$(dirname "$p2")"
p3=$(assembled_pocket "$C/bin/pocket")
check "a reused folder is touched" "$([ -n "$(find "$(dirname "$p3")" -maxdepth 0 -mtime -1)" ] && echo fresh)" fresh
O=$T/other; rm -rf "$O"; mkdir -p "$O"; cp -R "$C/bin" "$O/bin"; printf '# another copy\n' >> "$O/bin/pocket.d/$first"
assembled_pocket "$O/bin/pocket" > "$T/other.out"
check "a two-day-old copy in use survives another copy's first build" "$([ -f "$p3" ] && [ "${p3#"$AR"/}" != "$p3" ] && echo kept)" kept
# a root that is a link, or a file, is refused
rm -rf "$T/real" "$T/linkroot"; mkdir "$T/real"; ln -s "$T/real" "$T/linkroot"
r=$(POCKET_ASSEMBLED_ROOT=$T/linkroot assembled_pocket "$C/bin/pocket" 2>/dev/null); rc=$?
check "a root that is a link is refused" "$([ "$rc" != 0 ] && [ -z "$r" ] && echo refused)" refused
: > "$T/fileroot"
r=$(POCKET_ASSEMBLED_ROOT=$T/fileroot assembled_pocket "$C/bin/pocket" 2>/dev/null); rc=$?
check "a root that is a file is refused" "$([ "$rc" != 0 ] && [ -z "$r" ] && echo refused)" refused
# a part that cannot be joined gives no path
fresh; rm -f "$C/bin/pocket.d/$first"
r=$(assembled_pocket "$C/bin/pocket" 2>/dev/null); rc=$?
check "a tree that cannot be joined gives no path and a failure" "$([ "$rc" != 0 ] && [ -z "$r" ] && echo refused)" refused
unset POCKET_ASSEMBLED_ROOT
exit $fail
