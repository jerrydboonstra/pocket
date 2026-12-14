#!/usr/bin/env bash
# Tests for `pocket key add` on scratch paths, with a throwaway public key. It only adds the key: the program at
# ~/.local/bin/pocket comes from install.sh, so a test fails if anything is written under a bin directory.
# Run with: bash tests/test-key-add.sh
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# Touch map / build order for pocket-key-line-update:
# 1. tests/test-key-add.sh: fine, migrated and refusal cases pin new lines, rewrites, backups and repeat runs.
# 2. tests/test.sh: dispatcher guard and marker cases pin the single mode selector and no-command refusal.
# 3. bin/pocket: key_lines recognises the marker and rewrites only the command option on matching safe lines.
# 4. bin/pocket: verb_key_add stages rewrites beside authorized_keys, backs up, chmods and renames once.
# 5. bin/pocket: dispatch_mode owns door selection; the dispatcher drops the optional marker first.
# 6. docs/install.md: key setup and removal explain the marker, upgrading and rewrite backups.
# 7. tests/unit-readme-split.sh: accepted sentence changes track the revised install instructions.
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }   # GNU first: on Linux, stat -f is filesystem status and succeeds
mkdir -p "$T/home"
printf 'ssh-ed25519 AAAAexisting other@host\n' > "$T/ak"; chmod 600 "$T/ak"
ssh-keygen -q -t ed25519 -N '' -C "iphone-test" -f "$T/throwaway"
export HOME=$T/home POCKET_BIN=$T/bin/pocket POCKET_AUTHORIZED_KEYS=$T/ak
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny   # the repo's lib; no config or deny file of your own
binfiles() { find "$T/bin" "$T/home/.local/bin" -type f 2>/dev/null | wc -l | tr -d ' '; }
inst() { "$here/../bin/pocket" key add "$@"; }

out=$(inst "$T/throwaway.pub"); rc=$?
check "install from a file: exit" "$rc" 0
check "nothing is written under a bin directory" "$(binfiles)" 0
check "line added once" "$(wc -l < "$T/ak" | tr -d ' ')" 2
check "line is restrict,command + the key" "$(tail -1 "$T/ak" | grep -c "^restrict,command=\"$T/bin/pocket --door\" $(cut -d' ' -f1,2 "$T/throwaway.pub")")" 1
check "existing key kept" "$(head -1 "$T/ak")" "ssh-ed25519 AAAAexisting other@host"
check "authorized_keys mode 600" "$(mode "$T/ak")" 600
check "backup made" "$(ls "$T"/ak.bak-pocket-* | wc -l | tr -d ' ')" 1
check "fingerprint printed" "$(grep -c "$(ssh-keygen -lf "$T/throwaway.pub" | awk '{print $2}')" <<<"$out")" 1
check "no key text printed" "$(grep -c -E 'AAAA|BEGIN' <<<"$out")" 0
check "no private key made here" "$(ls "$T" | grep -c -E 'phone_ed25519|phone-key|pocket_ed25519|pocket-key')" 0

inst "$T/throwaway.pub" >/dev/null
check "rerun adds no second line" "$(wc -l < "$T/ak" | tr -d ' ')" 2
check "rerun writes nothing under a bin directory" "$(binfiles)" 0

# stdin
ssh-keygen -q -t ed25519 -N '' -C "second" -f "$T/second"
inst - < "$T/second.pub" >/dev/null
check "install from stdin" "$(wc -l < "$T/ak" | tr -d ' ')" 3

# rejections: nothing added, exit 1
before=$(cksum < "$T/ak")
reject() { # name, then command
  local name=$1; shift; "$@" >/dev/null 2>&1; local rc=$?
  check "$name: exit 1" "$rc" 1; check "$name: file unchanged" "$(cksum < "$T/ak")" "$before"
}
cat "$T/throwaway.pub" "$T/second.pub" > "$T/two"
reject "two key lines" inst "$T/two"
reject "a private key" inst "$T/throwaway"
printf 'ssh-ed25519 notbase64!! x\n' > "$T/bad"
reject "garbage after ssh-" inst "$T/bad"
printf 'command="id" %s\n' "$(cat "$T/throwaway.pub")" > "$T/opts"
reject "a line with options in front" inst "$T/opts"
: > "$T/empty"
reject "empty file" inst "$T/empty"
reject "missing file" inst "$T/nope"
reject "no argument" inst
check "the line names POCKET_BIN even though nothing is there" "$([ -e "$T/bin/pocket" ] && echo there || echo absent)" absent
# with no POCKET_BIN the line forces the installed pocket's absolute path
(unset POCKET_BIN; POCKET_AUTHORIZED_KEYS=$T/ak2 inst "$T/throwaway.pub" >/dev/null 2>&1)
check "no POCKET_BIN: the line forces ~/.local/bin/pocket" "$(grep -c "^restrict,command=\"$T/home/.local/bin/pocket --door\" ssh-ed25519 " "$T/ak2")" 1
check "forget mode is gone" "$(inst forget >/dev/null 2>&1; echo $?)" 1
# a key already in authorized_keys on a line that lets it do more than approve is refused, and nothing changes
ssh-keygen -q -t ed25519 -N '' -C "third" -f "$T/third"
key=$(cut -d' ' -f1,2 "$T/third.pub"); blob=${key#* }
# lineadd <lines...>: write them to a fresh authorized_keys, run key add for the third key, keep rc, output and both sums
lineadd() {
  rm -f "$T"/ak3 "$T"/ak3.bak-pocket-*; printf '%s\n' "$@" > "$T/ak3"; chmod 600 "$T/ak3"
  sum=$(cksum < "$T/ak3")
  out=$(POCKET_BIN=${pbin:-$T/bin/pocket} POCKET_AUTHORIZED_KEYS=$T/ak3 inst "$T/third.pub" 2>&1); rc=$?
}
backups() { find "$T" -name 'ak3.bak-pocket-*' | wc -l | tr -d ' '; }
refused() { # <what> <line numbers as the message names them> <lines...>
  local what=$1 nums=$2; shift 2; lineadd "$@"
  check "$what: exit 1" "$rc" 1
  check "$what: file unchanged" "$(cksum < "$T/ak3")" "$sum"
  check "$what: no backup" "$(backups)" 0
  check "$what: names the line" "$(grep -c -- "line $nums of " <<<"$out")" 1
  check "$what: no key text printed" "$(grep -c AAAA <<<"$out")" 0
}
c="command=\"$T/bin/pocket\""
refused "a bare line" 2 "ssh-ed25519 AAAAexisting other@host" "$key me@host"
refused "another command" 1 "restrict,command=\"/bin/sh\" $key"
refused "pocket with an argument" 1 "restrict,command=\"$T/bin/pocket run\" $key"
refused "a pocket in another folder" 1 "restrict,command=\"$T/other/pocket\" $key"
refused "no restrict" 1 "$c $key"
refused "no command" 1 "restrict $key"
for o in pty port-forwarding 'environment="POCKET_LIB=/tmp"' no-touch-required cert-authority; do
  refused "with $o" 1 "restrict,$c,$o $key"
done
refused "two commands" 1 "restrict,$c,$c $key"
refused "an unbalanced quote" 1 "restrict,command=\"$T/bin/pocket $key"
refused "a fine line and a bare one" 2 "restrict,$c $key" "$key"
refused "two bare lines" "1, 2" "$key" "  $key again"

fine() { # <what> <line>: an already-current line changes no bytes and makes no backup
  lineadd "$2"
  check "$1: exit" "$rc" 0
  check "$1: already installed" "$(grep -c '^already installed: ' <<<"$out")" 1
  check "$1: file unchanged" "$(cksum < "$T/ak3")" "$sum"
  check "$1: no backup" "$(backups)" 0
}
migrated() { # <what> <old line> <expected line>
  lineadd "$2"
  check "$1: exit" "$rc" 0
  check "$1: rewritten bytes" "$(cat "$T/ak3")" "$3"
  check "$1: backup" "$(backups)" 1
  check "$1: original bytes in backup" "$(cat "$T"/ak3.bak-pocket-*)" "$2"
  check "$1: mode 600" "$(mode "$T/ak3")" 600
  sum=$(cksum < "$T/ak3")
  out=$(POCKET_BIN=${pbin:-$T/bin/pocket} POCKET_AUTHORIZED_KEYS=$T/ak3 inst "$T/third.pub" 2>&1); rc=$?
  check "$1, again: exit" "$rc" 0
  check "$1, again: unchanged" "$(cksum < "$T/ak3")" "$sum"
  check "$1, again: no new backup" "$(backups)" 1
}
newc="command=\"$T/bin/pocket --door\""
fine "the new line pocket writes" "restrict,$newc $key"
fine "new form with from and expiry" "restrict,from=\"10.0.0.0/8,192.168.0.0/16\",expiry-time=\"20300101\",$newc $key"
migrated "old pocket with from and expiry" "restrict,from=\"10.0.0.0/8,192.168.0.0/16\",expiry-time=\"20300101\",$c $key comment" "restrict,from=\"10.0.0.0/8,192.168.0.0/16\",expiry-time=\"20300101\",$newc $key comment"
migrated "expiry and no- options" "RESTRICT,expiry-time=\"20300101\",no-pty,no-X11-forwarding,no-agent-forwarding,no-port-forwarding,no-user-rc,Command=\"$T/bin/pocket\" $key" "RESTRICT,expiry-time=\"20300101\",no-pty,no-X11-forwarding,no-agent-forwarding,no-port-forwarding,no-user-rc,Command=\"$T/bin/pocket --door\" $key"
migrated "old phone" "restrict,command=\"$T/bin/phone\" $key" "restrict,$newc $key"
# sshd runs the forced command as $SHELL -c "<command>", so a path the shell would split or expand never reaches pocket:
# key add refuses it, for a new line and an old one alike, and changes nothing.
badbin() { # <what> <pocket path> <lines...>
  local what=$1; pbin=$2; shift 2; lineadd "$@"
  check "$what: exit 1" "$rc" 1
  check "$what: file unchanged" "$(cksum < "$T/ak3")" "$sum"
  check "$what: no backup" "$(backups)" 0
  check "$what: says why" "$(grep -c "sshd's shell would misread it" <<<"$out")" 1
  check "$what: no key text printed" "$(grep -c AAAA <<<"$out")" 0
}
badbin "new line, path with space and comma" "$T/a b,c/pocket" "# no key yet"
badbin "old line, path with space and comma" "$T/a b,c/pocket" "restrict,command=\"$T/a b,c/pocket\" $key"
badbin "old line, path with a double quote" "$T/"'a"b'/pocket "restrict,command=\"$T/"'a\"b'"/pocket\" $key"
badbin "old line, path with a backslash" "$T/"'a\b'/pocket "restrict,command=\"$T/"'a\b'"/pocket\" $key"
for ch in '$' ';' "'" '`' '*' '&' '|' '(' '<' '~'; do
  badbin "path with $ch" "$T/a${ch}b/pocket" "# no key yet"
done
check "a refused path is never written" "$(grep -c pocket "$T/ak3")" 0
pbin="$T/a_b.c+d-e/pocket"
asnew_plain() { lineadd "# no key yet"; check "$1: exit" "$rc" 0; check "$1: line" "$(grep -c "^restrict,command=\"$pbin --door\" $key" "$T/ak3")" 1; }
asnew_plain "a path with _ . + and -"
pbin=
refused "marker plus another argument" 1 "restrict,command=\"$T/bin/pocket --door run\" $key"
refused "phone with marker" 1 "restrict,command=\"$T/bin/phone --door\" $key"
refused "new form without restrict" 1 "$newc $key"
refused "new form and a bare line" 2 "restrict,$newc $key" "$key"
# Multiple matching old lines are all updated; unrelated lines keep their place and exact bytes.
old="$(printf '# before\n  restrict,%s %s first\nssh-ed25519 AAAAother untouched\nrestrict,command=\"%s/phone\" %s second' "$c" "$key" "$T/bin" "$key")"
lineadd "$old"
check "multiple old lines: exit" "$rc" 0
want="$(printf '# before\n  restrict,%s %s first\nssh-ed25519 AAAAother untouched\nrestrict,%s %s second' "$newc" "$key" "$newc" "$key")"
check "multiple old lines: preserve other bytes" "$(cat "$T/ak3")" "$want"

# Rewriting preserves a missing final newline and the line's CRLF spelling.
printf 'restrict,%s %s\r\n# tail without newline' "$c" "$key" > "$T/ak3"
POCKET_AUTHORIZED_KEYS=$T/ak3 inst "$T/third.pub" >/dev/null 2>&1; rc=$?
check "rewrite with CRLF and no final newline: exit" "$rc" 0
check "rewrite with CRLF and no final newline: exact bytes" "$(cksum < "$T/ak3")" "$(printf 'restrict,%s %s\r\n# tail without newline' "$newc" "$key" | cksum)"
# Every change keeps a fresh backup, including two updates within one timestamp.
check "rewrite preserves the earlier backup" "$(backups)" 2
# Failure at the final rename cannot destroy the original, and staging is cleaned up.
lineadd "restrict,$c $key"
printf 'restrict,%s %s\n' "$c" "$key" > "$T/ak3"
sum=$(cksum < "$T/ak3")
mkdir -p "$T/fail-replace"
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/fail-replace/mv"; chmod +x "$T/fail-replace/mv"
out=$(PATH="$T/fail-replace:$PATH" POCKET_AUTHORIZED_KEYS=$T/ak3 inst "$T/third.pub" 2>&1); rc=$?
check "failed replacement: exit" "$rc" 1
check "failed replacement: original unchanged" "$(cksum < "$T/ak3")" "$sum"
check "failed replacement: no staging file" "$(find "$T" -name 'ak3.new.*' | wc -l | tr -d ' ')" 0

asnew() { # <what> <line>
  lineadd "$2"
  check "$1: exit" "$rc" 0
  check "$1: installed" "$(grep -c '^installed: ' <<<"$out")" 1
  check "$1: one line added" "$(wc -l < "$T/ak3" | tr -d ' ')" 2
}
asnew "only on a commented line" "  # $key"
asnew "only in another key's comment" "ssh-ed25519 AAAAexisting was $key"
asnew "only in another key's quoted option" "command=\"echo $blob\" ssh-ed25519 AAAAexisting x"
# a key file saved with a Windows line end and no comment is the same key
printf '%s\r\n' "$key" > "$T/crlf.pub"
printf '%s\n' "$key" > "$T/ak4"; sum=$(cksum < "$T/ak4")
out=$(POCKET_AUTHORIZED_KEYS=$T/ak4 inst "$T/crlf.pub" 2>&1); rc=$?
check "a CRLF key file, bare line: exit 1" "$rc" 1
check "a CRLF key file, bare line: file unchanged" "$(cksum < "$T/ak4")" "$sum"
: > "$T/ak5"
POCKET_AUTHORIZED_KEYS=$T/ak5 inst "$T/crlf.pub" >/dev/null 2>&1; POCKET_AUTHORIZED_KEYS=$T/ak5 inst "$T/crlf.pub" >/dev/null 2>&1
check "a CRLF key file added twice: one line" "$(wc -l < "$T/ak5" | tr -d ' ')" 1
check "a CRLF key file: no carriage return written" "$(grep -c $'\r' "$T/ak5")" 0

# sshd reads rsa-sha2-256 and rsa-sha2-512 as an RSA key's type
ssh-keygen -q -t rsa -b 2048 -N '' -C "" -f "$T/rsa"
rblob=$(cut -d' ' -f2 "$T/rsa.pub")
for a in rsa-sha2-256 rsa-sha2-512; do
  printf '%s %s\n' "$a" "$rblob" > "$T/ak6"; sum=$(cksum < "$T/ak6")
  out=$(POCKET_AUTHORIZED_KEYS=$T/ak6 inst "$T/rsa.pub" 2>&1); rc=$?
  check "a bare $a line: exit 1" "$rc" 1
  check "a bare $a line: file unchanged" "$(cksum < "$T/ak6")" "$sum"
  check "a bare $a line: names the line" "$(grep -c -- 'line 1 of ' <<<"$out")" 1
done

# ssh-keygen finding the key on more lines than pocket placed refuses too: a stub reports one it cannot see
mkdir -p "$T/stub"
cat > "$T/stub/ssh-keygen" <<EOS
#!/usr/bin/env bash
if [ "\$2" = "$T/ak7" ]; then echo "256 $(ssh-keygen -lf "$T/third.pub" | awk '{print $2}') x (ED25519)"; exit 0; fi
exec $(command -v ssh-keygen) "\$@"
EOS
chmod +x "$T/stub/ssh-keygen"
: > "$T/ak7"
PATH=$T/stub:$PATH POCKET_AUTHORIZED_KEYS=$T/ak7 inst "$T/third.pub" >/dev/null 2>&1; rc=$?
check "a key only ssh-keygen finds: exit 1" "$rc" 1
check "a key only ssh-keygen finds: nothing written" "$(wc -c < "$T/ak7" | tr -d ' ')" 0
# an authorized_keys with no newline at its end: pocket's line must not be glued onto the last one
fps() { ssh-keygen -lf "$1" 2>/dev/null | awk '{print $2}'; }
fpof() { ssh-keygen -lf "$1" | awk '{print $2}'; }
nonl() { # <what> <the file's last line, written with no newline> <fingerprints expected after>
  printf '%s' "$2" > "$T/ak8"; cp "$T/ak8" "$T/ak8.orig"
  out=$(POCKET_AUTHORIZED_KEYS=$T/ak8 inst "$T/third.pub" 2>&1); rc=$?
  check "$1: exit" "$rc" 0
  check "$1: ssh-keygen finds the keys" "$(fps "$T/ak8" | tr '\n' ' ')" "$3 "
  check "$1: the old bytes are kept at the start" "$(head -c "$(wc -c < "$T/ak8.orig" | tr -d ' ')" "$T/ak8" | cksum)" "$(cksum < "$T/ak8.orig")"
  sum=$(cksum < "$T/ak8")
  out=$(POCKET_AUTHORIZED_KEYS=$T/ak8 inst "$T/third.pub" 2>&1); rc=$?
  check "$1, again: already installed" "$(grep -c '^already installed: ' <<<"$out")" 1
  check "$1, again: file unchanged" "$(cksum < "$T/ak8")" "$sum"
}
nonl "no final newline after a key with no comment" "$(cut -d' ' -f1,2 "$T/second.pub")" "$(fpof "$T/second.pub") $(fpof "$T/third.pub")"
nonl "no final newline after a comment line" "# a note" "$(fpof "$T/third.pub")"
# empty, missing or newline-ended files get exactly the one line, no blank line
line="restrict,command=\"$T/bin/pocket --door\" $(cat "$T/third.pub")"
rm -f "$T/ak9"; POCKET_AUTHORIZED_KEYS=$T/ak9 inst "$T/third.pub" >/dev/null 2>&1
check "a missing file: only the line" "$(cksum < "$T/ak9")" "$(printf '%s\n' "$line" | cksum)"
: > "$T/ak9"; POCKET_AUTHORIZED_KEYS=$T/ak9 inst "$T/third.pub" >/dev/null 2>&1
check "an empty file: only the line" "$(cksum < "$T/ak9")" "$(printf '%s\n' "$line" | cksum)"
printf '# a note\n' > "$T/ak9"; POCKET_AUTHORIZED_KEYS=$T/ak9 inst "$T/third.pub" >/dev/null 2>&1
check "a newline-ended file: no blank line" "$(cksum < "$T/ak9")" "$(printf '# a note\n%s\n' "$line" | cksum)"
exit $fail
