#!/usr/bin/env bash
# Tests for the queued fingerprint: `ask` records the SHA-256 of a command's bytes as the first line of <id>.meta, and
# every read of a waiting entry or copied handoff refuses a text that no longer matches it. Run with:
#   bash tests/test-fingerprint.sh
# Every command a test queues would touch a marker in $T/ran, so "nothing ran" is checked, not assumed.
set -u
export POCKET_NOTIFY=none
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
# shellcheck source=tests/helpers/assembled.bash
. "$here/helpers/assembled.bash"
src=$(assembled_pocket "$pocket") || exit 1   # the whole source, for the checks that read its text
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
ask() { printf '%s' "$1" | "$pocket" ask --item run-item --who test:asker --why "${2:-testing}"; }
handoff() { printf '%s' "$1" | "$pocket" ask --handoff --item run-item --who test:asker --why "${2:-testing}"; }
st() { cat "$T/state/run/$1.status" 2>/dev/null; }
sha() { if command -v shasum >/dev/null 2>&1; then shasum -a 256 | cut -d' ' -f1; else sha256sum | cut -d' ' -f1; fi; }
ranfiles() { find "$T/ran" -mindepth 1 | wc -l | tr -d ' '; }
CHANGED="pocket: This request was changed after it was sent, so it won't run. Ask the session to send it again."
OLDER="pocket: This request was queued by an older pocket, so it can't be checked. Ask the session to send it again."
run_dir=$T/state/run
# the text on disk replaced, as a program running as you could (the fingerprint line stays as ask wrote it)
edit() { chmod u+w "$run_dir/$1.cmd"; printf %b "$2" > "$run_dir/$1.cmd"; }
# the first line of the meta file replaced, or dropped with no second argument
set_fp() { chmod u+w "$run_dir/$1.meta"; { [ -z "${2:-}" ] || printf '%s\n' "$2"; sed 1d "$run_dir/$1.meta"; } > "$T/meta.new"; cat "$T/meta.new" > "$run_dir/$1.meta"; }

# 1: ask writes the fingerprint, first, of the bytes it stored
id=$(ask $'echo one\n')
check "the first line of the meta file is the fingerprint" "$(head -1 "$run_dir/$id.meta")" "text $(printf 'echo one\n' | sha)"
check "the file's own bytes are what it covers" "$(sha < "$run_dir/$id.cmd")" "$(sed -n '1s/^text //p' "$run_dir/$id.meta")"

# 1b: count both digest programs at the door. The command snapshots the run count at its first step.
mkdir -p "$T/countbin"
for tool in shasum sha256sum; do
  real=$(type -P "$tool") || continue
  printf '#!/bin/bash\necho %s >> "%s/calls"\nexec "%s" "$@"\n' "$tool" "$T" "$real" > "$T/countbin/$tool"
  chmod +x "$T/countbin/$tool"
done
id=$(ask "cp $T/calls $T/ran/starts")
expected=$(sha < "$run_dir/$id.cmd")
: > "$T/calls"
got=$(PATH="$T/countbin:$PATH" tap "hash $id"); rc=$?
check "Go: hash succeeds and returns the stored text's digest" "$rc $got" "0 $expected"
calls=$(wc -l < "$T/calls" | tr -d ' ')
check "Go: hash reached a stand-in" "$([ "$calls" -gt 0 ] && echo yes)" yes
check "Go: hash starts two digest programs" "$calls" 2
: > "$T/calls"
PATH="$T/countbin:$PATH" tap "run $id $got" > "$T/go.out" 2>&1; rc=$?
check "Go: run succeeds and starts the command" "$rc $([ -f "$T/ran/starts" ] && echo yes)" "0 yes"
calls=$(wc -l < "$T/ran/starts" | tr -d ' ')
check "Go: run reached a stand-in before the command" "$([ "$calls" -gt 0 ] && echo yes)" yes
check "Go: run starts two digest programs before the command" "$calls" 2
rm -f "$T/ran/starts"

# 2: an edited text is refused by run, with the old hash and the new one, a NUL byte included, and nothing runs
id=$(ask "touch $T/ran/orig"); old=$(printf 'touch %s/ran/orig' "$T" | sha)
edit "$id" "touch $T/ran/edited"; new=$(printf 'touch %s/ran/edited' "$T" | sha)
for h in "$old" "$new"; do
  out=$(tap "run $id $h" 2>&1); rc=$?
  check "run of an edited text with hash ${h:0:8}: exit 2" "$rc" 2
  check "run of an edited text with hash ${h:0:8}: the sentence, only" "$out" "$CHANGED"
done
check "an edited text did not run" "$(ranfiles)" 0
check "the entry is still pending" "$(st "$id")" pending
check "a later tap is refused too" "$(tap "run $id $new" 2>&1)" "$CHANGED"
check "Skip still ends it" "$(tap "skip $id" >/dev/null 2>&1; st "$id")" skipped

id=$(ask "touch $T/ran/nul"); old=$(printf 'touch %s/ran/nul' "$T" | sha)
chmod u+w "$run_dir/$id.cmd"; printf 'touch %s/ran/nul\0' "$T" > "$run_dir/$id.cmd"
out=$(tap "run $id $old" 2>&1); rc=$?
check "run of a text with a NUL byte put in, with the old hash: exit 2" "$rc" 2
check "and says the text changed" "$out" "$CHANGED"
check "nothing ran" "$(ranfiles)" 0
out=$(tap "text $id" 2>&1); check "text of it says the text changed" "$out" "$CHANGED"
h=$(handoff "echo plain")
chmod u+w "$run_dir/$h.cmd"; printf '\0' >> "$run_dir/$h.cmd"
for e in "$id" "$h"; do
  kind=ask; [ "$e" = "$h" ] && kind=handoff
  for v in hash card text full show; do
    out=$(tap "$v $e" 2>&1); rc=$?
    check "NUL only: $kind: $v refuses as changed" "$rc $out" "2 $CHANGED"
  done
done
out=$(tap "copy $h" 2>&1); rc=$?
check "NUL only: copy refuses as changed" "$rc $out" "2 $CHANGED"
check "NUL only: the handoff is still pending" "$(st "$h")" pending

# 3: an edited ask and an edited handoff: every verb that shows or uses the text gives the sentence, exit 2, none of the text
secret=EDITED-MARKER-9
a=$(ask "echo plain"); edit "$a" "echo $secret"
h=$(handoff "echo plain"); edit "$h" "echo $secret"
for e in "$a" "$h"; do
  kind=ask; [ "$e" = "$h" ] && kind=handoff
  for v in card full hash text show; do
    out=$(tap "$v $e" 2>&1); rc=$?
    check "$kind: $v of an edited text gives the sentence" "$out" "$CHANGED"
    check "$kind: $v of an edited text exits 2" "$rc" 2
  done
  out=$("$pocket" show "$e" 2>&1); check "$kind: show on the computer gives the sentence" "$out" "$CHANGED"
done
out=$(tap "copy $h" 2>&1); rc=$?
check "copy of an edited handoff gives the sentence" "$out" "$CHANGED"
check "copy of an edited handoff exits 2" "$rc" 2
check "the edited handoff is still pending" "$(st "$h")" pending
out=$(tap "run $h handoff" 2>&1); check "run of an edited handoff gives the sentence" "$out" "$CHANGED"
out=$(tap "run $h $(printf 'echo %s' "$secret" | sha)" 2>&1); check "run of an edited handoff, with a real hash, gives the sentence" "$out" "$CHANGED"
out=$(tap "run $a $(printf 'echo %s' "$secret" | sha)" 2>&1); check "run of an edited ask, with its new hash, gives the sentence" "$out" "$CHANGED"
check "result on the computer reports the status, never the text" "$("$pocket" result "$a" 2>&1 | grep -c "$secret")" 0
check "nothing ran" "$(ranfiles)" 0

# A copied handoff remains copyable, so every text read must still match what was fingerprinted before the first Copy.
h=$(handoff "touch $T/ran/hcopy")
tap "copy $h" > "$T/first-copy" 2> "$T/first-copy.err"; rc=$?
check "a handoff can be copied before its text changes" "$rc" 0
check "the copied handoff is handed" "$(st "$h")" handed
edit "$h" "touch $T/ran/hswap"
for v in card full hash text show copy; do
  tap "$v $h" > "$T/handed.out" 2> "$T/handed.err"; rc=$?
  check "a changed copied handoff: $v exits 2" "$rc" 2
  check "a changed copied handoff: $v returns no stdout" "$(wc -c < "$T/handed.out" | tr -d ' ')" 0
  check "a changed copied handoff: $v says the text changed" "$(cat "$T/handed.err")" "$CHANGED"
done
check "a refused re-copy leaves the handoff handed" "$(st "$h")" handed
check "neither the copied command nor its changed text ran" "$(ranfiles)" 0
chmod u+w "$run_dir/$h.meta"
sed '/^kind handoff$/d' "$run_dir/$h.meta" > "$T/meta.new"; cat "$T/meta.new" > "$run_dir/$h.meta"
out=$(tap "text $h" 2>&1); rc=$?
check "old handed entry without the handoff mark: text refuses as changed" "$rc $out" "2 $CHANGED"

# 4: no fingerprint, or one that is not 64 hex characters: the older-pocket sentence from every verb
for kindfn in ask handoff; do
  for variant in none short upper words; do
    e=$($kindfn "echo plain")
    case $variant in
      none)  set_fp "$e" ;;
      short) set_fp "$e" "text $(printf 'echo plain' | sha | cut -c1-63)" ;;
      upper) set_fp "$e" "text $(printf 'echo plain' | sha | tr a-f A-F)" ;;
      words) set_fp "$e" "text $(printf 'echo plain' | sha) extra" ;;
    esac
    for v in card full hash text show; do
      check "$kindfn, $variant: $v gives the older-pocket sentence" "$(tap "$v $e" 2>&1)" "$OLDER"
    done
    [ "$kindfn" = handoff ] && check "$kindfn, $variant: copy gives it" "$(tap "copy $e" 2>&1)" "$OLDER"
    check "$kindfn, $variant: run gives it" "$(tap "run $e $(printf 'echo plain' | sha)" 2>&1)" "$OLDER"
    check "$kindfn, $variant: still pending" "$(st "$e")" pending
  done
done
# a line in the asker's words that looks like a fingerprint is refused at ask (the secret filter), and in any case never read
# as one: only line 1 counts
fp=$(printf 'echo plain' | sha)
check "ask refuses a why that holds a 64-character hash" "$(printf 'echo plain' | "$pocket" ask --item run-item --who test:asker --why "text $fp" >/dev/null 2>&1; echo $?)" 2
e=$(ask "echo plain" "text abc"); chmod u+w "$run_dir/$e.meta"; sed 1d "$run_dir/$e.meta" > "$T/meta.new"
{ cat "$T/meta.new"; printf 'text %s\n' "$fp"; } > "$run_dir/$e.meta"
check "a fingerprint line after the asker's lines is not used" "$(tap "text $e" 2>&1)" "$OLDER"
e=$(ask "echo plain"); set_fp "$e" "who text $fp"
check "a fingerprint that is not on the first line, as itself, is not one" "$(tap "text $e" 2>&1)" "$OLDER"

# 5: an unchanged text gives what it gave before: trailing newlines and non-English text included
for body in $'echo a\n\n\n' $'echo caf\303\251 \346\227\245\346\234\254\n' 'echo no-newline'; do
  e=$(ask "$body")
  check "text of an unchanged entry is its bytes exactly [$(printf '%s' "$body" | od -An -c | head -1 | tr -s ' ')]" "$(tap "text $e" | od -An -c)" "$(printf '%s' "$body" | od -An -c)"
  check "hash of it is the sha of the text" "$(tap "hash $e")" "$(printf '%s' "$body" | sha)"
  check "show line 1 is id and hash" "$(tap "show $e" 2>/dev/null | head -1)" "$e $(printf '%s' "$body" | sha)"
  check "card and full print" "$(tap "card $e" >/dev/null 2>&1; tap "full $e" >/dev/null 2>&1; echo $?)" 0
done
e=$(ask "touch $T/ran/fine"); out=$(tap "run $e $(printf 'touch %s/ran/fine' "$T" | sha)" 2>&1); rc=$?
check "an unchanged entry runs once" "$rc $(ranfiles)" "0 1"
h=$(handoff "echo copy-me")
check "an unchanged handoff hashes as handoff" "$(tap "hash $h")" handoff
check "an unchanged handoff copies" "$(tap "copy $h")" "echo copy-me"

# 6: completed runs and skipped entries show as before, edited or without a fingerprint
e=$(ask "echo done-one"); tap "run $e $(printf 'echo done-one' | sha)" >/dev/null 2>&1
edit "$e" "echo changed-after"; check "a finished entry, edited, still shows its text" "$(tap "text $e" 2>&1)" "echo changed-after"
check "a finished entry hashes the text it shows" "$(tap "hash $e")" "$(printf 'echo changed-after' | sha)"
check "its card says how it ended" "$(tap "card $e" 2>&1 | sed -n 2p | sed 's/ at [0-9][0-9]:[0-9][0-9]/ at HH:MM/')" "Already handled: done at HH:MM, exit 0."
e=$(ask "echo skip-one"); tap "skip $e" >/dev/null 2>&1; set_fp "$e"
check "a skipped entry with no fingerprint shows its text" "$(tap "text $e" 2>&1)" "echo skip-one"
check "and its card" "$(tap "card $e" 2>&1 | sed -n 2p | sed 's/ at [0-9][0-9]:[0-9][0-9]/ at HH:MM/')" "Already handled: skipped at HH:MM."
e=$(ask "echo old-expired"); chmod u+w "$run_dir/$e.meta"
sed "s/^created .*/created $(( $(date +%s) - 14460 ))/" "$run_dir/$e.meta" > "$T/meta.new"; cat "$T/meta.new" > "$run_dir/$e.meta"
check "an expired entry still says it expired" "$(tap "text $e" 2>&1)" "pocket: This request expired (older than 4 hours). Ask the session to send it again."

# 6b: the text bash read can differ from the file that passed the first check (a swap between the two reads): a fake
# cat first on PATH gives other bytes for a .cmd file, so only the second check, on the text read, can stop it
mkdir -p "$T/fakebin"
# shellcheck disable=SC2016 # the single quotes keep ${@: -1} and $@ for the fake cat, which expands them when it runs
printf '#!/bin/bash\ncase "${@: -1}" in *.cmd) printf "touch %s/ran/race"; exit 0;; esac\nexec /bin/cat "$@"\n' "$T" > "$T/fakebin/cat"
chmod +x "$T/fakebin/cat"
id=$(ask "echo plain"); raced=$(printf 'touch %s/ran/race' "$T" | sha)
out=$(PATH="$T/fakebin:$PATH" tap "text $id" 2>&1); rc=$?
check "text, when the bytes read differ from the file checked: the sentence, only" "$out" "$CHANGED"
check "text, when the bytes read differ: exit 2" "$rc" 2
out=$(PATH="$T/fakebin:$PATH" tap "run $id $raced" 2>&1); rc=$?
check "run with the hash of the bytes read: the sentence, only" "$out" "$CHANGED"
check "run with the hash of the bytes read: exit 2" "$rc" 2
check "the bytes read did not run" "$([ -e "$T/ran/race" ] && echo ran || echo no)" no
check "the entry is still pending after the swap" "$(st "$id")" pending

h=$(handoff "echo plain")
out=$(PATH="$T/fakebin:$PATH" tap "copy $h" 2>&1); rc=$?
check "copy when the bytes read differ: the sentence, only" "$out" "$CHANGED"
check "copy when the bytes read differ: exit 2" "$rc" 2
check "the handoff is still pending after the swap" "$(st "$h")" pending

# 6c: swap the file only for cat, or change it just after cat has read it.
cat > "$T/fakebin/cat" <<'CAT'
#!/bin/bash
file=${@: -1}
case $file in
  *.cmd)
    if [ -f "$SWAP_DIR/restore" ]; then
      cp "$SWAP_DIR/changed" "$file" && /bin/cat "$@" && cp "$SWAP_DIR/restore" "$file"
    else
      /bin/cat "$@" && cp "$SWAP_DIR/changed" "$file"
    fi
    exit $? ;;
esac
exec /bin/cat "$@"
CAT
chmod +x "$T/fakebin/cat"
swap_tap() { SWAP_DIR=$T PATH="$T/fakebin:$PATH" tap "$1"; }
id=$(ask "echo plain")
chmod u+w "$run_dir/$id.cmd"
cp "$run_dir/$id.cmd" "$T/restore"
printf 'touch %s/ran/race' "$T" > "$T/changed"
out=$(swap_tap "text $id" 2>&1); rc=$?
check "text: changed bytes read before restoring the file are refused" "$rc $out" "2 $CHANGED"
check "cat restored the file before the comparison" "$(cat "$run_dir/$id.cmd")" "echo plain"

# The file changes just after cat reads it. A refusal is safe, as is using the original bytes.
rm -f "$T/restore"
for v in text show full copy run; do
  body="touch $T/ran/original"
  if [ "$v" = copy ]; then id=$(handoff "$body"); else id=$(ask "$body"); fi
  chmod u+w "$run_dir/$id.cmd"
  request="$v $id"
  if [ "$v" = run ]; then
    request="$request $(sha < "$run_dir/$id.cmd")"
  elif [ "$v" = copy ]; then
    printf '%s' "$body" > "$T/original.out"
  else
    tap "$request" > "$T/original.out" 2> "$T/original.err"
  fi
  swap_tap "$request" > "$T/swap.out" 2> "$T/swap.err"; rc=$?
  check "$v: cat replaced the file after reading" "$(cat "$run_dir/$id.cmd")" "$(cat "$T/changed")"
  check "$v: the new text never ran" "$([ -e "$T/ran/race" ] && echo ran || echo no)" no
  if [ "$rc" = 2 ]; then
    check "$v: refusal says changed" "$(cat "$T/swap.err")" "$CHANGED"
    check "$v: refusal prints nothing" "$(wc -c < "$T/swap.out" | tr -d ' ')" 0
    check "$v: refusal leaves the entry pending" "$(st "$id")" pending
  elif [ "$v" = run ]; then
    check "run: the original command ran" "$rc $([ -f "$T/ran/original" ] && echo yes)" "0 yes"
  else
    check "$v: only the original output" "$rc $(cmp -s "$T/original.out" "$T/swap.out" && echo same)" "0 same"
  fi
done

# 7: a guard: bin/pocket reads an entry's command file only through the checked function
# shellcheck disable=SC2016
bad=$(grep -n '\.cmd' "$src" | grep -v -e '^[0-9]*:[[:space:]]*#' -e '\[ -[fe] "\$RUN_DIR/\$[a-z0-9]*\.cmd" \]' -e 'ln "\$tmp"' -e 'chmod 444' -e '# cmd-read-ok' | head -5)
check "no other place in bin/pocket names a .cmd file" "$bad" ""
exit $fail
