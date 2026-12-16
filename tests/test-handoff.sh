#!/usr/bin/env bash
# Tests for handoffs: `pocket ask --handoff` queues a command that Go never runs; the phone copies it to the clipboard
# with `copy <id>` and opens the terminal app, so you paste and run it yourself. Run with:
#   bash tests/test-handoff.sh
# Every command a test queues would touch a marker in $T/ran, so "nothing ran" is checked, not assumed.
set -u
export POCKET_NOTIFY=none     # no notification here; test-notify.sh covers the push
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX)
trap 'rm -rf "$T"' EXIT
export POCKET_STATE_DIR=$T/state POCKET_KILL_GRACE=1
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny
mkdir -p "$T/ran"
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
tap() { SSH_ORIGINAL_COMMAND=$1 SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door; }
handoff() { printf '%s' "$1" | "$pocket" ask --handoff --item run-item --who test:asker --why "${2:-testing}"; }
ask() { printf '%s' "$1" | "$pocket" ask --item run-item --who test:asker --why "${2:-testing}"; }
st() { cat "$T/state/run/$1.status" 2>/dev/null; }
sha() { if command -v shasum >/dev/null 2>&1; then shasum -a 256 | cut -d' ' -f1; else sha256sum | cut -d' ' -f1; fi; }
count() { local f n=0; for f in "$@"; do [ -e "$f" ] && n=$((n + 1)); done; echo "$n"; }   # files a glob matches
# an entry edited on disk, with the fingerprint written to match: so a check after the fingerprint's own is tested alone
refp() { chmod u+w "$T/state/run/$1.meta"; { printf 'text %s\n' "$({ shasum -a 256 2>/dev/null || sha256sum; } < "$T/state/run/$1.cmd" | cut -d' ' -f1)"; sed 1d "$T/state/run/$1.meta"; } > "$T/meta.refp"; cat "$T/meta.refp" > "$T/state/run/$1.meta"; }
ranfiles() { count "$T"/ran/*; }
OLD_SHORTCUT='This needs the current Pocket Shortcut: update it (see docs/phone.md, Replacing a shortcut).'
report() { # name, command, handled wording; reports are stdout, while copy refusals stay stderr and exit 2
  local out rc
  out=$(tap "$2" 2>"$T/report.err"); rc=$?
  check "$1: exit 0" "$rc" 0
  out=${out/ at [0-9][0-9]:[0-9][0-9]/ at HH:MM}
  check "$1: stdout" "$out" "$3"
  check "$1: no stderr" "$(cat "$T/report.err")" ""
}

# 1: a command the never-queue list refuses to run can be handed off; it is stored and shown like an ask
cmd="sudo touch $T/ran/sudo"
check "ask refuses it to run (exit 2)" "$(ask "$cmd" >/dev/null 2>&1; echo $?)" 2
id=$(handoff "$cmd" "a handoff")
check "ask --handoff prints an 8-hex id" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$id")" 1
check "the handoff is pending" "$(st "$id")" pending
check "show prints its text" "$("$pocket" show "$id" | tail -n 1)" "$cmd"
check "result says what to do with a handoff" "$("$pocket" result "$id" | grep -c -x 'Do: copy it from the card and run it yourself, or Skip')" 1

# 2: Go never runs a handoff, even with the right hash; the phone reads "handoff" in place of a hash
check "hash prints handoff, not a hash" "$(tap "hash $id")" handoff
h=$(printf '%s' "$cmd" | sha)
out=$(tap "run $id $h" 2>&1); rc=$?
check "run refuses a handoff (exit 2)" "$rc" 2
check "run says to update the Shortcut, in one line" "$out" "pocket: $OLD_SHORTCUT"
check "nothing ran" "$(ranfiles)" 0
check "the handoff is still pending" "$(st "$id")" pending

# 2b: an older Shortcut (before handoffs) reads "handoff" from hash and sends it with Go, as Go sends a hash:
# It answered "not a hash"; it says to update the Shortcut, and nothing runs.
out=$(tap "run $id $(tap "hash $id")" 2>&1); rc=$?
check "an old Shortcut's Go on a handoff is refused (exit 2)" "$rc" 2
check "an old Shortcut's Go on a handoff says to update the Shortcut" "$out" "pocket: $OLD_SHORTCUT"
check "any other word in the hash's place says the same" "$(tap "run $id notahash" 2>&1)" "pocket: $OLD_SHORTCUT"
check "nothing ran" "$(ranfiles)" 0
check "the handoff is still pending" "$(st "$id")" pending
check "an unknown id with a bad hash still says not a hash" "$(tap "run 0badc0de notahash" 2>&1)" "pocket: not a hash"

# 2c: a handoff written while run is checking: the kind is checked again once the entry is known to exist, so Go still
# never runs it. A sed on PATH hides the entry's kind from the first lookup only, as if the entry was not there yet.
mkdir -p "$T/late"; real_sed=$(command -v sed)
printf '#!/usr/bin/env bash\nif [ "$*" = "-n s/^kind //p %s" ] && [ ! -e %s ]; then : > %s; exit 0; fi\nexec %s "$@"\n' \
  "$T/state/run/$id.meta" "$T/late/seen" "$T/late/seen" "$real_sed" > "$T/late/sed"
chmod 755 "$T/late/sed"
out=$(PATH="$T/late:$PATH" tap "run $id $h" 2>&1); rc=$?
check "a handoff the first check missed: the shim hid its kind once" "$([ -e "$T/late/seen" ] && echo yes)" yes
check "a handoff the first check missed is still refused (exit 2)" "$rc" 2
check "it says to update the Shortcut" "$out" "pocket: $OLD_SHORTCUT"
check "nothing ran" "$(ranfiles)" 0
check "the handoff is still pending" "$(st "$id")" pending

# 3: the card says it waits for a copy, not a Go
check "the card's second line" "$(tap "card $id" | sed -n 2p)" "Waiting: Copy puts it on your clipboard · Skip drops it"
check "Full command says the same" "$(tap "full $id" | grep -c -x 'Waiting: Copy puts it on your clipboard · Skip drops it')" 1
check "Full command shows the command" "$(tap "full $id" | grep -c -x -F "$cmd")" 1

# 4: copy prints the text exactly and marks it handed off; another Copy returns only those bytes on stdout.
check "copy prints the text exactly" "$(tap "copy $id")" "$cmd"
check "it is handed off" "$(st "$id")" handed
tap "copy $id" > "$T/recopy.out" 2> "$T/recopy.err"; rc=$?
check "a second copy succeeds" "$rc" 0
check "a second copy keeps stdout clipboard-clean" "$(cmp -s "$T/recopy.out" "$T/state/run/$id.cmd" && echo same)" same
check "a second copy reports the first copy on stderr" "$(sed 's/ at [0-9][0-9]:[0-9][0-9]/ at HH:MM/' "$T/recopy.err")" 'Copied before at HH:MM'
check "a copied handoff's card offers the first copy time" "$(tap "card $id" | sed -n 2p | sed 's/ at [0-9][0-9]:[0-9][0-9]/ at HH:MM/')" 'Copied before at HH:MM'
report "skip after a copy reports the handoff" "skip $id" "Already handled: handed off at HH:MM."
report "Go after a copy reports the handoff" "run $id $h" "Already handled: handed off at HH:MM."
report "an old Shortcut's Go after a copy reports the handoff" "run $id handoff" "Already handled: handed off at HH:MM."
check "repeat taps leave the handoff handed" "$(st "$id")" handed
check "nothing ran" "$(ranfiles)" 0

# 5: copy refuses an ask (Go runs those), and Skip ends a handoff as it ends an ask
a=$(ask "touch $T/ran/ask")
check "copy refuses an ask (exit 2)" "$(tap "copy $a" >/dev/null 2>&1; echo $?)" 2
check "the ask is still pending" "$(st "$a")" pending
s=$(handoff "touch $T/ran/skip")
check "skip ends a handoff" "$(tap "skip $s" >/dev/null 2>&1; st "$s")" skipped
check "copy after a skip is refused" "$(tap "copy $s" >/dev/null 2>&1; echo $?)" 2
report "an old Shortcut's Go on a skipped handoff says how it ended" "run $s handoff" "Already handled: skipped at HH:MM."

# 6: the text checks refuse a handoff as they refuse an ask: what is pasted into a terminal must read as it runs
check "a control character is refused" "$(handoff $'echo a\x1b[2Kb' >/dev/null 2>&1; echo $?)" 2
check "a bidi override is refused" "$(handoff $'echo \xe2\x80\xaeab' >/dev/null 2>&1; echo $?)" 2
check "a zero-width space is refused" "$(handoff $'echo a\xe2\x80\x8bb' >/dev/null 2>&1; echo $?)" 2
check "secret-like text is refused, not handed off" "$(handoff "echo ghp_$(printf 'a%.0s' $(seq 36))" >/dev/null 2>&1; echo $?)" 2
check "a secret-like why is refused" "$(printf 'echo x' | "$pocket" ask --handoff --item run-item --who test:asker --why "ghp_$(printf 'a%.0s' $(seq 36))" >/dev/null 2>&1; echo $?)" 2
check "no entry was written for them" "$(count "$T"/state/run/*.cmd)" 3

# 7: copy and expiry: a handoff past 4 hours is not copied
o=$(handoff "touch $T/ran/old")
chmod u+w "$T/state/run/$o.meta"; sed -i.bak "s/^created .*/created $(( $(date +%s) - 14401 ))/" "$T/state/run/$o.meta"
check "copy refuses an expired handoff (exit 2)" "$(tap "copy $o" >/dev/null 2>&1; echo $?)" 2
check "it reads expired" "$(st "$o")" expired
check "nothing ran" "$(ranfiles)" 0

# 8: an entry edited after ask is checked again at copy: refused, and left free, so Skip still ends it
e=$(handoff "echo edited")
chmod u+w "$T/state/run/$e.cmd"; printf 'echo a\033[2Kb' > "$T/state/run/$e.cmd"; refp "$e"
check "copy refuses an edited entry with a control character (exit 2)" "$(tap "copy $e" >/dev/null 2>&1; echo $?)" 2
check "it is still pending" "$(st "$e")" pending
check "Skip still ends it" "$(tap "skip $e" >/dev/null 2>&1; st "$e")" skipped
b=$(handoff "echo blank")
chmod u+w "$T/state/run/$b.cmd"; printf 'echo b\n\n\n\n\n\n\n\necho c' > "$T/state/run/$b.cmd"; refp "$b"
check "copy refuses an edited entry with more than 5 blank lines in a row (exit 2)" "$(tap "copy $b" >/dev/null 2>&1; echo $?)" 2
check "it is still pending too" "$(st "$b")" pending
check "nothing ran" "$(ranfiles)" 0
# copy's refusals are read on the phone: one sentence, no verb list under it
said() { { tap "$1" >/dev/null; } 2>&1; }
check "copy on an ask reads as one sentence" "$(said "copy $a")" "pocket: copy takes a handoff; Go runs an ask"
e2=$(handoff "echo edited")
chmod u+w "$T/state/run/$e2.cmd"; printf 'echo a\033[2Kb' > "$T/state/run/$e2.cmd"; refp "$e2"
check "copy's control-character refusal is one line, no verb list" "$(said "copy $e2" | wc -l | tr -d ' '):$(said "copy $e2" | grep -c '^verbs:')" 1:0
check "copy's blank-run refusal is one line, no verb list" "$(said "copy $b" | wc -l | tr -d ' '):$(said "copy $b" | grep -c '^verbs:')" 1:0
check "copy's two text refusals are those sentences" "$(said "copy $e2"; said "copy $b")" "pocket: the command text has a control character other than newline and tab"$'\n'"pocket: the command text has more than 5 blank lines in a row"
k=$(handoff "echo secret")
chmod u+w "$T/state/run/$k.cmd"; printf 'echo ghp_%s' "$(printf 'a%.0s' $(seq 36))" > "$T/state/run/$k.cmd"; refp "$k"
check "copy's secret refusal reads as one sentence" "$(said "copy $k")" "pocket: the command text looks like it holds a secret"
GAP='the command text has a gap wider than 40 columns in a line (a tab counts as 8)'
wide=$(printf 'echo a%*secho b' 41 '')
check "a handoff with a wide gap is refused" "$(handoff "$wide" 2>&1 | head -1)" "pocket: ask: $GAP"
check "a handoff with a folder is refused the same" "$(printf '%s' "$wide" | "$pocket" ask --handoff --cwd "$T" --item run-item --who test:asker --why z 2>&1 | head -1)" "pocket: ask: $GAP"
g1=$(handoff "echo first"); g2=$(handoff "echo again"); tap "copy $g2" >/dev/null 2>&1
for g in "$g1" "$g2"; do chmod u+w "$T/state/run/$g.cmd"; printf '%s' "$wide" > "$T/state/run/$g.cmd"; refp "$g"; done
check "a first copy refuses a wide gap" "$(said "copy $g1")" "pocket: $GAP"
check "and it is still pending" "$(st "$g1")" pending
check "a repeat copy refuses it too" "$(said "copy $g2")" "pocket: $GAP"
check "and it stays handed" "$(st "$g2")" handed
check "neither copies anything" "$({ tap "copy $g1"; tap "copy $g2"; } 2>/dev/null | wc -c | tr -d ' ')" 0
check "a handoff still carries a command naming a protected file" "$(handoff "cat ~/.bashrc" | grep -c -E '^[0-9a-f]{8}$')" 1
check "and copies nothing" "$(tap "copy $k" 2>/dev/null | wc -c | tr -d ' ')" 0

# 9: --cwd stores the quoted prefix before the command, so Full and Copy agree. Pasting it from a different folder
# reaches the requested folder; shell syntax in a folder name is literal, and a failed cd never runs the command.
cwd_handoff() { printf '%s' "$1" | "$pocket" ask --handoff --cwd "$2" --item run-item --who test:asker --why testing; }
# Interactive stdin models a stock zsh paste without bracketed paste or INTERACTIVE_COMMENTS.
# Empty prompts keep echoed results readable without changing shell options; -c parses the whole string first.
paste_zsh() { (cd "$T" && printf '%s\n' "$1" | env PS1= PS2= RPS1= zsh -f -i); }
# shellcheck disable=SC2016 # Shell syntax in the folder name must stay literal until the paste is tested.
for folder in "$T/plain" "$T/space dir" "$T/quote'dir" "$T/hash # folder" "$T/"'literal $HOME $(touch injected) `touch backtick`; [*]'; do
  mkdir -p "$folder"
  c=$(cwd_handoff "pwd -P > '$T/pasted'" "$folder" 2>"$T/err"); rc=$?
  check "cwd '$folder': queued" "$rc" 0
  if [ "$rc" = 0 ]; then
    stored=$(cat "$T/state/run/$c.cmd")
    full=$(tap "full $c")
    f=$T/state/run/$c.cmd; lines=$(tr -cd '\n' < "$f" | wc -c | tr -d ' '); [ -z "$(tail -c 1 "$f" | tr -d '\n')" ] || lines=$((lines + 1))
    check "cwd '$folder': Full shows the whole card and stored command" "$full" "testing
Waiting: Copy puts it on your clipboard · Skip drops it
from test:asker on run-item

$lines lines · $(wc -c < "$f" | tr -d ' ') bytes
$stored
end of command · fingerprint $({ shasum -a 256 2>/dev/null || sha256sum; } < "$f" | cut -c1-12)"
    copied=$(tap "copy $c")
    check "cwd '$folder': Copy matches stored command" "$copied" "$stored"
    check "cwd '$folder': Copy ends at the closing fi, with no newline" "$(tap "copy $c" | tail -c 3 | od -An -c | tr -d ' ')" '\nfi'
    check "cwd '$folder': nothing executed while queuing or copying" "$([ -e "$T/pasted" ] && echo ran || echo no)" no
    (cd "$T" && bash -c "$copied")
    check "cwd '$folder': pasted command reaches the folder" "$(cat "$T/pasted")" "$(cd "$folder" && pwd -P)"
    rm -f "$T/pasted"
    check "cwd '$folder': shell syntax in the path did not execute" "$([ -e "$T/injected" ] || [ -e "$T/backtick" ] && echo ran || echo no)" no
  fi
done
c=$(cwd_handoff 'echo untouched' "/one space/quote'dir")
check "cwd: quotes in stored text use shell single-quote escaping" "$(cat "$T/state/run/$c.cmd" 2>/dev/null)" "if builtin cd '/one space/quote'\\''dir'; then
echo untouched
fi"
c=$(cwd_handoff "touch '$T/ran/bad-cd'" "$T/missing")
copied=$(tap "copy $c")
(cd "$T" && bash -c "$copied") >/dev/null 2>&1
check "cwd: a missing folder skips the conditional body" "$?" 0
check "cwd: a failed cd wrote no marker" "$([ -e "$T/ran/bad-cd" ] && echo ran || echo no)" no
c=$(cwd_handoff "touch '$T/ran/bad-cd-first'
touch '$T/ran/bad-cd-later'" "$T/missing")
copied=$(tap "copy $c")
(cd "$T" && bash -c "$copied") >/dev/null 2>&1
check "cwd: a missing folder skips every line of the conditional body" "$?" 0
check "cwd: no later line ran after a failed cd" "$([ -e "$T/ran/bad-cd-later" ] && echo ran || echo no)" no
rm -f "$T/ran/bad-cd-later"
for joined in "touch '$T/ran/bad-cd-first'; touch '$T/ran/bad-cd-later'" "touch '$T/ran/bad-cd-first' || touch '$T/ran/bad-cd-later'"; do
  c=$(cwd_handoff "$joined" "$T/missing")
  copied=$(tap "copy $c")
  (cd "$T" && bash -c "$copied") >/dev/null 2>&1
  check "cwd: a missing folder skips a joined command" "$?" 0
  check "cwd: no joined command ran after a failed cd" "$([ -e "$T/ran/bad-cd-later" ] && echo ran || echo no)" no
  rm -f "$T/ran/bad-cd-later"
done
heredoc_cmd=$(cat <<'CMD'
cat <<'POCKET_END' > heredoc-result
literal } and {
POCKET_END
pwd -P > heredoc-pwd
CMD
)
c=$(cwd_handoff "$heredoc_cmd" "$T/plain")
copied=$(tap "copy $c")
(cd "$T" && bash -c "$copied")
check 'cwd: a pasted heredoc still runs' "$?" 0
check 'cwd: heredoc content survives the wrapper' "$(cat "$T/plain/heredoc-result")" 'literal } and {'
check 'cwd: commands after the heredoc run in the requested folder' "$(cat "$T/plain/heredoc-pwd")" "$(cd "$T/plain" && pwd -P)"
c=$(cwd_handoff "$heredoc_cmd" "$T/missing")
copied=$(tap "copy $c")
(cd "$T" && bash -c "$copied") >/dev/null 2>&1
check 'cwd: a missing folder skips a heredoc command list' "$?" 0
check 'cwd: no heredoc command ran outside its folder' "$([ -e "$T/heredoc-result" ] || [ -e "$T/heredoc-pwd" ] && echo ran || echo no)" no

# A command must parse on its own before a folder can wrap it in a conditional.
syntax_before=$(count "$T"/state/run/*.cmd)
for invalid in $'echo a\n}\necho b' 'echo a &&' 'echo a |' "echo '" 'print -l foo(:r)' \
  'echo a }; else echo ESCAPED' 'echo a } elif true; then echo ESCAPED' $'true }\nelse\necho ESCAPED'; do
  out=$(cwd_handoff "$invalid" "$T/plain" 2>&1); rc=$?
  check 'cwd: invalid standalone shell is refused with exit 64' "$rc" 64
  check 'cwd: standalone shell refusal is one explanatory line' "$out" 'pocket: ask: the command must be valid shell by itself to carry a folder'
done
for invalid_wrapped in "echo a \\" $'cat <<POCKET_END\nheredoc body'; do
  out=$(cwd_handoff "$invalid_wrapped" "$T/plain" 2>&1); rc=$?
  check 'cwd: a broken wrapped command is refused with exit 64' "$rc" 64
  check 'cwd: wrapped shell refusal is one explanatory line' "$out" 'pocket: ask: the command must be valid shell by itself to carry a folder'
done
check 'cwd: invalid standalone shell wrote no entry' "$(count "$T"/state/run/*.cmd)" "$syntax_before"
valid_multiline=$'echo first\necho second'
c=$(cwd_handoff "$valid_multiline" "$T/plain"); rc=$?
check 'cwd: valid standalone multiline shell is accepted' "$rc" 0
check 'cwd: valid multiline shell has the conditional wrapper' "$(cat "$T/state/run/$c.cmd")" "if builtin cd '$T/plain'; then
$valid_multiline
fi"
c=$(handoff $'echo a\n}\necho b')
check 'without cwd: standalone shell syntax is unchanged' "$(cat "$T/state/run/$c.cmd")" $'echo a\n}\necho b'
c=$(handoff $'echo unchanged\n\n')
check "without cwd: original bytes are kept" "$(cat "$T/state/run/$c.cmd"; printf x)" $'echo unchanged\n\nx'

# 10: invalid folders are refused before an entry is written; checks apply to the whole prefixed command too.
before=$(count "$T"/state/run/*.cmd)
bad_cwd() {
  local out rc
  out=$(cwd_handoff 'echo x' "$2" 2>&1); rc=$?
  check "$1: exit 2" "$rc" 2
  check "$1: reason" "$(grep -c -F -- "$3" <<<"$out")" 1
}
bad_cwd 'empty cwd' '' '--cwd must be an absolute path'
bad_cwd 'relative cwd' 'relative/dir' '--cwd must be an absolute path'
# shellcheck disable=SC2088 # A literal tilde is invalid input; expanding it would test a different path.
bad_cwd 'tilde cwd' '~/dir' '--cwd must be an absolute path'
bad_cwd 'newline cwd' $'/tmp/a\nb' '--cwd must be one line without control characters'
bad_cwd 'tab cwd' $'/tmp/a\tb' '--cwd must be one line without control characters'
bad_cwd 'control cwd' $'/tmp/a\x1bb' '--cwd must be one line without control characters'
bad_cwd 'hidden cwd' $'/tmp/a\xe2\x80\x8bb' 'invisible or direction-changing Unicode character'
bad_cwd 'bidi cwd' $'/tmp/a\xe2\x80\xaeb' 'invisible or direction-changing Unicode character'
bad_cwd 'oversized cwd' "/$(printf '%02000d' 0)" '--cwd is over 2000 bytes'
bad_cwd 'secret-like cwd' "/tmp/ghp_$(printf 'a%.0s' $(seq 36))" 'looks like it holds a secret'
out=$(printf 'echo x' | "$pocket" ask --cwd /tmp --item run-item --who test:asker --why testing 2>&1); rc=$?
check 'cwd without handoff: exit 2' "$rc" 2
check 'cwd without handoff: reason' "$(grep -c -F -- '--cwd needs --handoff' <<<"$out")" 1
check 'cwd with empty command: exit 2' "$(cwd_handoff '' /tmp >/dev/null 2>&1; echo $?)" 2
check 'cwd prefix counts toward the 2000-byte command cap' "$(cwd_handoff "$(printf '%02000d' 0)" /tmp >/dev/null 2>&1; echo $?)" 2
check 'invalid cwd wrote no entry' "$(count "$T"/state/run/*.cmd)" "$before"

# 11: handoff guidance names the option and whose computer the path belongs to.
for doc in docs/reference.md docs/phone.md plugin/skills/pocket/SKILL.md; do
  check "$doc: documents --cwd" "$(grep -q -F -- '--cwd' "$here/../$doc"; echo $?)" 0
  check "$doc: folder belongs to the asker" "$(grep -q -F -- "asker's computer" "$here/../$doc"; echo $?)" 0
  check "$doc: shows the conditional form" "$(grep -q -F -- "if builtin cd '<dir>'; then" "$here/../$doc"; echo $?)" 0
  check "$doc: explains standalone bash syntax" "$(grep -q -F -- 'valid bash on its own; zsh-only syntax cannot carry a folder.' "$here/../$doc"; echo $?)" 0
  check "$doc: explains exit 64" "$(grep -q -F -- 'Exit 64 means' "$here/../$doc"; echo $?)" 0
  # shellcheck disable=SC2016 # The backticks are literal Markdown, not test-shell substitutions.
  check "$doc: explains word-start # refusal" "$(grep -q -F -- 'A word-start `#` is refused, even in quotes, because bash and interactive zsh read comments differently.' "$here/../$doc"; echo $?)" 0
done
check 'reference: a handoff can store its folder prefix' "$(grep -q -F -- 'to a handoff to store' "$here/../docs/reference.md"; echo $?)" 0
check 'phone: a handoff may carry its folder' "$(grep -q -F -- 'A handoff may carry its folder.' "$here/../docs/phone.md"; echo $?)" 0
check 'skill: pass the folder the command expects' "$(grep -q -F -- 'when the command expects a folder, pass' "$here/../plugin/skills/pocket/SKILL.md"; echo $?)" 0

# The pasted wrapper must gate stray-brace commands in both shells, including zsh's else reinterpretation.
for stray_brace in 'echo a } ; echo ESCAPED' 'echo a } else { echo ESCAPED' \
  'echo a } else echo ESCAPED' 'echo a }}; echo ESCAPED' '{ echo a; } ; echo ESCAPED' \
  'echo a fi ; echo ESCAPED' 'echo a then; echo ESCAPED'; do
  c=$(cwd_handoff "$stray_brace" "$T/missing")
  copied=$(tap "copy $c")
  out=$(cd "$T" && bash -c "$copied" 2>&1)
  check "cwd: bash gates '$stray_brace' with a missing folder" "$(grep -c -x ESCAPED <<<"$out")" 0
  if command -v zsh >/dev/null 2>&1; then
    out=$(paste_zsh "$copied" 2>&1)
    check "cwd: zsh gates '$stray_brace' with a missing folder" "$(grep -c -x ESCAPED <<<"$out")" 0
  else
    echo 'skip zsh stray-brace paste: zsh is not installed'
  fi
done

if command -v zsh >/dev/null 2>&1; then
  zsh_commands=(
    'printf first > zsh-marker; printf second >> zsh-marker'
    'false || printf second > zsh-marker'
    $'printf first > zsh-marker\nprintf second >> zsh-marker'
    $'cat <<\'POCKET_END\' > zsh-marker\nliteral } and {\nPOCKET_END'
  )
  zsh_expected=(firstsecond second firstsecond 'literal } and {')
  for i in "${!zsh_commands[@]}"; do
    c=$(cwd_handoff "${zsh_commands[$i]}" "$T/plain")
    copied=$(tap "copy $c")
    paste_zsh "$copied" >"$T/zsh-out" 2>&1; rc=$?
    check "cwd: zsh case $i runs in its folder" "$rc" 0
    check "cwd: zsh case $i preserves joined, multiline or heredoc text" "$(cat "$T/plain/zsh-marker")" "${zsh_expected[$i]}"
    rm -f "$T/plain/zsh-marker"
    c=$(cwd_handoff "${zsh_commands[$i]}" "$T/missing")
    copied=$(tap "copy $c")
    paste_zsh "$copied" >"$T/zsh-out" 2>&1
    check "cwd: zsh case $i skips the conditional body after a failed cd" "$?" 0
    check "cwd: zsh case $i wrote nothing outside its folder" "$([ -e "$T/zsh-marker" ] && echo ran || echo no)" no
    rm -f "$T/zsh-marker"
  done
else
  echo 'skip zsh joined, multiline and heredoc pastes: zsh is not installed'
fi

# A word-start # means different things in bash and stock interactive zsh, even when quoted.
hash_before=$(count "$T"/state/run/*.cmd)
hash_reason='pocket: ask: a # comment reads differently in bash and in an interactive zsh; drop the comment, or hand off without --cwd'
for hash_command in 'echo a # ; fi ; echo ESCAPED' '# note' $'echo a\n# note' $'echo a\t# note' \
  'echo a;# note' 'echo a &# note' 'echo a |# note' $'(# note\necho a)' '(echo a)# note' \
  "echo '# note'" 'echo "# note"' "echo 'a # note'"; do
  out=$(cwd_handoff "$hash_command" "$T/missing" 2>&1); rc=$?
  check "cwd: word-start # is refused in '$hash_command'" "$rc" 64
  check 'cwd: comment refusal is one explanatory line' "$out" "$hash_reason"
done
check 'cwd: refused # comments wrote no entry' "$(count "$T"/state/run/*.cmd)" "$hash_before"
# shellcheck disable=SC2016 # These are literal command texts, not expressions for this test shell to expand.
for hash_command in 'echo a#b' 'echo $#' 'echo ${#x}' "curl 'https://x/#y'"; do
  c=$(cwd_handoff "$hash_command" "$T/plain" 2>"$T/err"); rc=$?
  check "cwd: an in-word # is allowed in '$hash_command'" "$rc" 0
done
hash_escape='echo a # ; fi ; echo ESCAPED'
c=$(handoff "$hash_escape")
check 'without cwd: word-start # handoff text is unchanged' "$(tap "copy $c")" "$hash_escape"
if command -v zsh >/dev/null 2>&1; then
  c=$(cwd_handoff "$hash_escape" "$T/missing" 2>"$T/err"); rc=$?
  if [ "$rc" = 0 ]; then
    copied=$(tap "copy $c")
    out=$(paste_zsh "$copied" 2>&1)
    check 'cwd: interactive zsh cannot escape through a # comment with a missing folder' "$(grep -c -x ESCAPED <<<"$out")" 0
  else
    check 'cwd: interactive zsh escape is refused before a paste is queued' "$rc" 64
  fi
else
  echo 'skip interactive zsh comment escape: zsh is not installed'
fi

# A last line holding only spaces or tabs leaves a newline behind the command, which a paste would run.
blanktail=$(handoff "touch '$T/ran/blanktail'"$'\n \t\n  ')
tap "copy $blanktail" > "$T/blank-copy"
printf '%s' "touch '$T/ran/blanktail'" > "$T/want-blank"
check 'a copy drops trailing blank lines, spaces and tabs with them' "$(cmp -s "$T/blank-copy" "$T/want-blank" && echo same)" same
spaced=$(handoff 'echo kept   ')
check 'a copy keeps the spaces at the end of its last command line' "$(tap "copy $spaced"; printf x)" 'echo kept   x'

# A copied handoff has no expiry, and re-copy never replaces the first copy's timestamp or lock.
recopy=$(handoff "touch '$T/ran/recopy'"$'\n\n')
tap "copy $recopy" > "$T/first-copy"
printf '%s' "touch '$T/ran/recopy'" > "$T/want-copy"   # the stored text without its trailing newlines: a paste never runs itself
check 'the first copy is the text without its trailing newlines' "$(cmp -s "$T/first-copy" "$T/want-copy" && echo same)" same
check 'the stored text keeps them' "$(tail -c 2 "$T/state/run/$recopy.cmd" | od -An -c | tr -d ' ')" '\n\n'
touch -t 200001010101 "$T/state/run/$recopy.status"
chmod u+w "$T/state/run/$recopy.meta"
sed -i.bak "s/^created .*/created $(( $(date +%s) - 14460 ))/" "$T/state/run/$recopy.meta"
recopy_mtime=$(stat -c %Y "$T/state/run/$recopy.status" 2>/dev/null || stat -f %m "$T/state/run/$recopy.status")
recopy_at=$(date -r "$T/state/run/$recopy.status" +%H:%M)
tap "copy $recopy" > "$T/recopy.out" 2> "$T/recopy.err"; rc=$?
check 'a copied handoff older than four hours copies again' "$rc" 0
check 're-copy is the same text, without trailing newlines' "$(cmp -s "$T/recopy.out" "$T/want-copy" && echo same)" same
check 're-copy says when it was first copied' "$(cat "$T/recopy.err")" "Copied before at $recopy_at"
check 're-copy preserves the first copy mtime' "$(stat -c %Y "$T/state/run/$recopy.status" 2>/dev/null || stat -f %m "$T/state/run/$recopy.status")" "$recopy_mtime"
check 're-copy leaves its original lock in place' "$([ -e "$T/state/run/$recopy.lock" ] && echo yes)" yes
check 'the card uses the first copy time' "$(tap "card $recopy" | sed -n 2p)" "Copied before at $recopy_at"
check 'Full uses the first copy time' "$(tap "full $recopy" | sed -n 2p)" "Copied before at $recopy_at"
check 'result offers re-copy or withdraw' "$("$pocket" result "$recopy" | grep -c -x 'Do: copy it again from the card and run it yourself, or withdraw it')" 1

out=$("$pocket" withdraw "$recopy" --who test:other 2>&1); rc=$?
check 'another session cannot withdraw a copied handoff' "$rc" 1
check 'a refused withdraw leaves the handoff copyable' "$(st "$recopy")" handed
recopy_entries=$(count "$T/state/run/"*.cmd)
printf 'echo replacement' | "$pocket" ask --replaces "$recopy" --item run-item --who test:asker --why testing > "$T/replace.out" 2> "$T/replace.err"; rc=$?
check 'replacing a copied handoff remains out of scope and refused' "$rc" 1
check 'replacing a copied handoff returns no new entry id' "$(wc -c < "$T/replace.out" | tr -d ' ')" 0
check 'replacing a copied handoff writes no new entry' "$(count "$T/state/run/"*.cmd)" "$recopy_entries"
check 'a refused replacement leaves the handoff handed' "$(st "$recopy")" handed
out=$("$pocket" withdraw "$recopy" --who test:asker 'no longer needed' 2>&1); rc=$?
check 'the original session can withdraw a copied handoff' "$rc" 0
check 'withdraw ends the copied handoff' "$(st "$recopy")" withdrawn
tap "copy $recopy" > "$T/withdraw-copy.out" 2> "$T/withdraw-copy.err"; rc=$?
check 'Copy after withdraw is refused' "$rc" 2
check 'Copy after withdraw returns no clipboard text' "$(wc -c < "$T/withdraw-copy.out" | tr -d ' ')" 0
check 'Copy after withdraw keeps the withdrawn explanation' "$(cat "$T/withdraw-copy.err")" 'pocket: This request was withdrawn by the session that sent it.'

# Re-copy reruns every existing text check; an ended handoff still takes the existing refusal path.
recopy=$(handoff 'echo checked')
tap "copy $recopy" >/dev/null
chmod u+w "$T/state/run/$recopy.cmd"
for recopy_bad in $'echo a\033[2Kb' $'echo a\xe2\x80\x8bb' $'echo a\n\n\n\n\n\n\n\necho b' $'echo a\n\xc2\xa0\necho b' $'echo a\n\xe2\xa0\x80\necho b' "echo ghp_$(printf 'a%.0s' $(seq 36))"; do
  printf '%s' "$recopy_bad" > "$T/state/run/$recopy.cmd"
  refp "$recopy"   # keep this loop testing text validation independently of the stored fingerprint
  tap "copy $recopy" > "$T/bad-copy.out" 2> "$T/bad-copy.err"; rc=$?
  check 're-copy refuses changed text that fails a text check' "$rc" 2
  check 'a text-check refusal returns no clipboard text' "$(wc -c < "$T/bad-copy.out" | tr -d ' ')" 0
  check 'a text-check refusal leaves the handoff handed' "$(st "$recopy")" handed
done
replaced=$(handoff 'echo replaced')
newer=$(printf 'echo newer' | "$pocket" ask --replaces "$replaced" --item run-item --who test:asker --why testing)
tap "copy $replaced" > "$T/replaced-copy.out" 2> "$T/replaced-copy.err"; rc=$?
check 'Copy of a replaced handoff is refused' "$rc" 2
check 'Copy of a replaced handoff names the replacement' "$(cat "$T/replaced-copy.err")" "pocket: This request was replaced by a newer one ($newer); use that notification."
check 'Copy of a replaced handoff returns no text' "$(wc -c < "$T/replaced-copy.out" | tr -d ' ')" 0

for doc in docs/reference.md docs/phone.md; do
  check "$doc: handoffs remain copyable until withdrawn" "$(grep -q -F 'until withdrawn' "$here/../$doc"; echo $?)" 0
done
check 'reference no longer promises one Copy only' "$(grep -c -F 'copied at most once' "$here/../docs/reference.md")" 0
check 'recopy and withdraw never ran a command' "$(ranfiles)" 0
exit $fail
