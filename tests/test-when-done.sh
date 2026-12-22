#!/usr/bin/env bash
# Tests for `pocket ask --when-done <session>`: when the entry has finished, pocket tells that session once, in a message
# of its own, through the user's tell_command or, with none, a line in tells.log. Run with:
#   bash tests/test-when-done.sh
# The temp dir is short on purpose, as in test-run.sh: the secret filter refuses a long run of path characters.
set -u
export POCKET_NOTIFY=none
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX)
trap 'jobs -p | xargs kill 2>/dev/null; rm -rf "$T"' EXIT
export POCKET_STATE_DIR=$T/state POCKET_KILL_GRACE=1
# a temporary copy of pocket with its lib beside it, whose account home is the scratch home: pocket loads the lib beside
# its own script, and the real lookup of the account's home ignores HOME
mkdir -p "$T/checkout/bin" "$T/checkout/.git"
cp "$pocket" "$T/checkout/bin/pocket"; cp -R "$here/../lib" "$T/checkout/lib"; cp "$here/../VERSION" "$T/checkout/VERSION"
# shellcheck disable=SC2016 # the temporary config function reads its own environment when called
printf '_pocket_account_home() {\n  if [ -n "${TEST_ACCOUNT_HOME_FAIL:-}" ] && [ -e "$TEST_ACCOUNT_HOME_FAIL" ]; then\n    : > "$TEST_ACCOUNT_HOME_FAIL.seen"; return 1\n  fi\n  printf %%s "%s"\n}\n' "$T/home" >> "$T/checkout/lib/config.sh"
pocket=$T/checkout/bin/pocket
export POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
mkdir -p "$T/bin"
# the user's tell_command: one line for each call, `<session>|<message>|<POCKET_EXIT>|<ending>|<item>|<POCKET_SESSION>|<folder>`
cat > "$T/tell" <<'EOS'
#!/usr/bin/env bash
printf '%s|%s|%s|%s|%s|%s|%s\n' "$1" "$2" "$POCKET_EXIT" "$POCKET_ENDING" "$POCKET_ITEM" "$POCKET_SESSION" "$PWD" >> "$TOLD"
EOS
chmod +x "$T/tell"
export TOLD=$T/told
# which tell_command every pocket call sees: it is read only from the user's own config file (`use none`: no tell_command)
use() { mkdir -p "$HOME/.config/pocket"; if [ "$1" = none ]; then : > "$HOME/.config/pocket/config"; else printf 'tell_command=%s\n' "$T/$1" > "$HOME/.config/pocket/config"; fi; chmod 600 "$HOME/.config/pocket/config"; }
use tell
# a program named like a session: it must never run
printf '#!/bin/sh\necho ran >> %s/canary-ran\n' "$T" > "$T/bin/canary"; chmod +x "$T/bin/canary"
export PATH=$T/bin:$PATH
fail=0 point=0
first=()   # the first failure of each point, said again at the end: the dev runner shows only the last FAIL lines
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; return; fi
  echo "FAIL $1: got '$2', want '$3'"; fail=1
  [ -n "${first[point]:-}" ] || first[point]="FAIL point $point, $1: got '$2', want '$3'"
}
tap() { SSH_ORIGINAL_COMMAND=$1 SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door; }
ask() { printf '%s' "$1" | "$pocket" ask --item wd-item --who test:asker --why testing --does "a when-done test" "${@:2}"; }   # command [options...]
hashof() { "$pocket" show "$1" | head -1 | cut -d' ' -f2; }
go() { tap "run $1 $(hashof "$1")" > /dev/null; }
age() {  # id seconds: make the entry that many seconds older
  local meta=$T/state/run/$1.meta created
  created=$(sed -n 's/^created //p' "$meta")
  chmod 600 "$meta"; sed "s/^created .*/created $(( created - $2 ))/" "$meta" > "$meta.new" && cat "$meta.new" > "$meta"; rm -f "$meta.new"
}
entries() { find "$T/state/run" -name '*.cmd' 2>/dev/null | wc -l | tr -d ' '; }   # cmd-read-ok
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
# wait up to <seconds> for <file> to hold something, then print it
# (both return at once when ask queued nothing: no run is coming)
got() {  # file seconds
  local i
  [ -n "${id-x}" ] || return 0
  for ((i = 0; i < $2 * 10; i++)); do [ -s "$1" ] && break; sleep 0.1; done
  cat "$1" 2>/dev/null
}
# wait up to <seconds> for `result <id>` to print <line>
result_has() {  # id line seconds
  local i
  [ -n "$1" ] || { echo no; return; }
  for ((i = 0; i < $3 * 5; i++)); do "$pocket" result "$1" 2>/dev/null | grep -q -x -F "$2" && { echo yes; return; }; sleep 0.2; done
  echo no
}
S=mac:test-session
# wait up to <seconds> for a line about <id> in the tell file, then print it
told() {  # id seconds
  local i
  [ -n "$1" ] || return 0
  for ((i = 0; i < $2 * 10; i++)); do grep -q -F "|pocket $1 " "$TOLD" 2>/dev/null && break; sleep 0.1; done
  grep -F "|pocket $1 " "$TOLD" 2>/dev/null | head -1
}
tells_of() { grep -c -F "|pocket $1 " "$TOLD" 2>/dev/null; true; }
want() { printf '%s|pocket %s (wd-item): %s, exit %s|%s|%s|wd-item|%s' "$S" "$1" "$2" "$3" "$3" "$2" "$S"; }   # id ending code (the folder follows)
# an entry with no waiter, as after a reboot: ask without the flag, then write the record by hand (session, limit)
orphan_of() {  # -> id of a skipped entry whose session nobody is waiting to tell
  local id
  id=$(ask $'exit 0\n'); tap "skip $id" > /dev/null
  printf '%s\n120\n' "$S" > "$T/state/run/$id.whendone"; chmod 600 "$T/state/run/$id.whendone"
  echo "$id"
}
# ---- 1: a tapped run tells its own exit code ----
point=1
id=$(ask $'exit 3\n' --when-done $S)
go "$id"
check "a failed run: the session, the message, the variables" "$(told "$id" 10)" "$(want "$id" failed 3)|$HOME"
id=$(ask $'exit 0\n' --when-done $S)
go "$id"
check "a run that succeeded: 0 done" "$(told "$id" 10)" "$(want "$id" "done" 0)|$HOME"
check "result says it told" "$(result_has "$id" 'when-done: ran, exit 0' 10)" yes
check "the stored record is owner-only" "$(mode_of "$T/state/run/$id.whendone")" 600
check "its log is owner-only" "$(mode_of "$T/state/run/$id.whendone.log")" 600
check "the record holds the session and the limit only" "$(tr '\n' ' ' < "$T/state/run/$id.whendone")" "$S 120 "
check "the line comes before the output" "$("$pocket" result "$id" | grep -n -e '^when-done:' -e '^--- output' | cut -d: -f2 | tr '\n' ' ')" "when-done --- output "
check "result --wait prints the line too" "$("$pocket" result "$id" --wait 5 | grep -c -x -F 'when-done: ran, exit 0')" 1
id=$(ask $'exit 0\n')
go "$id"
check "an entry without the flag prints no when-done line" "$("$pocket" result "$id" | grep -c '^when-done:')" 0

# ---- 2: every other end ----
point=2
id=$(ask $'exit 0\n' --when-done $S); tap "skip $id" > /dev/null
check "skipped" "$(told "$id" 10)" "$(want "$id" skipped 125)|$HOME"
id=$(ask $'exit 0\n' --when-done $S); "$pocket" withdraw "$id" --who test:asker > /dev/null
check "withdrawn" "$(told "$id" 10)" "$(want "$id" withdrawn 125)|$HOME"
old=$(ask $'exit 0\n' --when-done $S)
new=$(ask $'exit 0\n' --replaces "$old")
check "superseded: the old entry's session is told" "$(told "$old" 10)" "$(want "$old" superseded 125)|$HOME"
check "the new entry carries none of it" "$([ -e "$T/state/run/$new.whendone" ] && echo yes || echo no)" no
"$pocket" withdraw "$new" --who test:asker > /dev/null
id=$(ask $'exit 0\n' --when-done $S)
chmod u+w "$T/state/run/$id.cmd"; printf 'sudo true\n' > "$T/state/run/$id.cmd"   # cmd-read-ok
chmod u+w "$T/state/run/$id.meta"
{ printf 'text %s\n' "$({ shasum -a 256 2>/dev/null || sha256sum; } < "$T/state/run/$id.cmd" | cut -d' ' -f1)"; sed 1d "$T/state/run/$id.meta"; } > "$T/meta.new"; cat "$T/meta.new" > "$T/state/run/$id.meta"   # cmd-read-ok
tap "run $id $(hashof "$id")" > /dev/null 2>&1
check "refused at the tap" "$(told "$id" 10)" "$(want "$id" refused 125)|$HOME"
id=$(ask $'exit 0\n' --when-done $S); age "$id" 14460
check "expired" "$(told "$id" 10)" "$(want "$id" expired 125)|$HOME"

# ---- 3: a run cut short ----
point=3
id=$(ask $'exit 0\n' --when-done $S)
printf '%s 1 1\n' "$(( $(date +%s) - 300 ))" > "$T/state/run/$id.started"; echo running > "$T/state/run/$id.status"
start=$SECONDS
check "cut short" "$(told "$id" 20)" "$(want "$id" cut-short 125)|$HOME"
check "after the settle wait" "$(( SECONDS - start >= 3 ))" 1

# ---- 4: once, and gave up is final ----
point=4
id=$(ask $'exit 0\n' --when-done $S)
tap "skip $id" > /dev/null
for i in 1 2 3 4 5; do "$pocket" result "$id" > /dev/null & done; wait
told "$id" 10 > /dev/null; sleep 3
check "a waiter and five catch-ups tell once" "$(tells_of "$id")" 1

id=$(orphan_of)
for i in 1 2 3 4 5 6; do "$pocket" result "$id" > /dev/null & done; wait
told "$id" 10 > /dev/null; sleep 3
check "six catch-ups at once tell once" "$(tells_of "$id")" 1

# a real waiter that gives up: a damaged .started never counts as past its end
id=$(ask $'exit 0\n' --when-done $S)
echo garbage > "$T/state/run/$id.started"; echo running > "$T/state/run/$id.status"
age "$id" 20000
check "the waiter gives up, and result says so" "$(result_has "$id" 'when-done: gave up' 20)" yes
echo skipped > "$T/state/run/$id.status"
"$pocket" result "$id" > /dev/null; "$pocket" result "$id" > /dev/null; sleep 3
check "a later catch-up tells no one" "$(tells_of "$id")" 0
check "and it still says gave up" "$("$pocket" result "$id" | grep -c -x -F 'when-done: gave up')" 1

# the reviewer's conditions: ask never waits on its waiter, which stays alive while the entry waits
( out=$(ask $'exit 0\n' --when-done $S); echo "$out" > "$T/cap" ) &
check "out=\$(pocket ask ...) returns at once" "$([ -n "$(got "$T/cap" 5)" ] && echo yes || echo no)" yes
"$pocket" withdraw "$(cat "$T/cap" 2>/dev/null)" --who test:asker > /dev/null 2>&1

# the catch-up itself refuses the device's environment, whatever calls it
mkdir -p "$T/fn/run"; : > "$T/fn/run/0123abcd.whendone"
guard=$(SSH_ORIGINAL_COMMAND=x bash -c '
  set -uf; RUN_DIR=$1
  # the sed program sits in a variable: bash 3.2 brace-expands it when written inside the eval argument
  prog="/^whendone_catch_up() {/,/^}/p"; eval "$(sed -n "$prog" "$2")"
  meta_get() { : > "$1.looked"; : > "$RUN_DIR/looked"; }; whendone_catch_up; echo "rc $?"' _ "$T/fn/run" "$pocket")
check "a catch-up with SSH_ORIGINAL_COMMAND set returns" "$guard" 'rc 0'
check "and looks at nothing" "$([ -e "$T/fn/run/looked" ] && echo looked || echo nothing)" nothing

# edited on disk after ask: checked again when it fires
# shellcheck disable=SC2016 # literal text, or a script's own text: expanded when it runs, not here
for bad in 'x;y' '$(id)' 'a b'; do
  id=$(ask $'exit 0\n' --when-done $S)
  printf '%s\n120\n' "$bad" > "$T/state/run/$id.whendone"
  tap "skip $id" > /dev/null
  check "an edited session name '$bad': gave up" "$(result_has "$id" 'when-done: gave up' 10)" yes
  check "and the log says why" "$(grep -c 'session name' "$T/state/run/$id.whendone.log")" 1
  check "and nobody was told" "$(tells_of "$id")" 0
done
id=$(ask $'exit 0\n' --when-done $S)
mv "$T/state/run/$id.whendone" "$T/linked-record"; ln -s "$T/linked-record" "$T/state/run/$id.whendone"
tap "skip $id" > /dev/null
check "a record that is a link: gave up" "$(result_has "$id" 'when-done: gave up' 10)" yes
check "nobody was told" "$(tells_of "$id")" 0

# a status pocket doesn't know
id=$(ask $'exit 0\n' --when-done $S)
echo odd > "$T/state/run/$id.status"
check "an unknown status" "$(told "$id" 10)" "$(want "$id" unknown 125)|$HOME"

# ---- 5: a failing or slow tell_command changes nothing and nobody waits for it ----
point=5
printf '#!/bin/sh\necho kept-tell-output\nexit 5\n' > "$T/tell-fail"; chmod +x "$T/tell-fail"
use tell-fail
id=$(ask $'echo kept-output; exit 4\n' --when-done $S)
go "$id"
check "a failing tell_command: its exit code is shown" "$(result_has "$id" 'when-done: ran, exit 5' 10)" yes
check "its output is kept" "$(grep -c kept-tell-output "$T/state/run/$id.whendone.log")" 1
check "the entry's own result is unchanged" "$("$pocket" result "$id" | grep -c -x -e 'status failed' -e 'exit 4' -e 'kept-output')" 3
use tell
printf '#!/bin/sh\necho begun > %s/slow\nsleep 30\necho ended >> %s/slow\n' "$T" "$T" > "$T/tell-slow"; chmod +x "$T/tell-slow"
use tell-slow
export POCKET_WHEN_DONE_LIMIT=4
start=$SECONDS
id=$(ask $'echo slow; exit 0\n' --when-done $S)
check "ask does not wait on the waiter" "$(( SECONDS - start <= 3 ))" 1
unset POCKET_WHEN_DONE_LIMIT
# time the tap and the result call only, not the wait for tell-slow to start (a loaded host can take seconds)
start=$SECONDS
go "$id"
waited=$(( SECONDS - start ))
got "$T/slow" 10 > /dev/null
start=$SECONDS
shown=$("$pocket" result "$id")
waited=$(( waited + SECONDS - start ))
check "while it runs, result says running" "$(printf '%s\n' "$shown" | grep -c -x -F 'when-done: running')" 1
check "neither the tap nor result waited on it" "$(( waited <= 3 ))" 1
check "stopped at the limit" "$(result_has "$id" 'when-done: stopped after 4 s' 20)" yes
check "and its process is gone" "$(cat "$T/slow")" begun
check "the entry is still done" "$("$pocket" result "$id" | grep -c -x -F 'status done')" 1
use tell
id=$(ask $'exit 0\n' --when-done $S)
check "before the end it says not run yet" "$("$pocket" result "$id" | grep -c -x -F 'when-done: not run yet')" 1
"$pocket" withdraw "$id" --who test:asker > /dev/null

# `running` does not stick once whoever ran the command is gone
id=$(orphan_of)
echo fired > "$T/state/run/$id.whendone.fired"
check "just fired, no result yet: running" "$("$pocket" result "$id" | grep -c -x -F 'when-done: running')" 1
touch -t 202001010000 "$T/state/run/$id.whendone.fired"
check "long after: no result recorded" "$("$pocket" result "$id" | grep -c -x -F 'when-done: no result recorded')" 1
# a limit that is not a positive whole number is 60, so a two-second tell_command is not stopped
printf '#!/bin/sh\nsleep 2\n' > "$T/tell-two"; chmod +x "$T/tell-two"
use tell-two
for bad in 0 abc; do
  id=$(POCKET_WHEN_DONE_LIMIT=$bad ask $'exit 0\n' --when-done $S); tap "skip $id" > /dev/null
  check "POCKET_WHEN_DONE_LIMIT=$bad falls back" "$(result_has "$id" 'when-done: ran, exit 0' 15)" yes
done
use tell
# the log is capped, and the command is not blocked by it
printf '#!/bin/sh\nseq 30000\n' > "$T/tell-long"; chmod +x "$T/tell-long"
use tell-long
id=$(ask $'exit 0\n' --when-done $S); tap "skip $id" > /dev/null
check "a long output: the command ends by itself" "$(result_has "$id" 'when-done: ran, exit 0' 15)" yes
check "and the log says it was cut" "$(tail -n 1 "$T/state/run/$id.whendone.log")" '[output cut at 64 KB]'
check "at about 64 KB" "$(( $(wc -c < "$T/state/run/$id.whendone.log") < 65600 ))" 1
use tell

# ---- 6: what ask refuses ----
point=6
refused() {  # name, then ask's options; exit 2 and nothing queued
  local before name=$1 rc; shift
  before=$(entries)
  ask $'exit 0\n' "$@" > /dev/null 2> "$T/err"; rc=$?
  check "$name: exit 2" "$rc" 2
  check "$name: nothing queued" "$(entries)" "$before"
}
refused "a command" --when-done 'echo hi'
refused "a semicolon" --when-done 'x;y'
# shellcheck disable=SC2016 # literal text, or a script's own text: expanded when it runs, not here
refused "a command substitution" --when-done '$(id)'
refused "a space" --when-done 'a b'
refused "a tab" --when-done $'a\tb'
refused "a newline" --when-done $'a\nb'
refused "a trailing newline" --when-done $'a\n'
refused "a hidden character" --when-done $'a\xe2\x80\xaeb'
refused "an empty value" --when-done ''
refused "a leading dash" --when-done '-x'
refused "a leading dot" --when-done '.x'
refused "over 80 characters" --when-done "$(printf 'a%.0s' $(seq 81))"
check "and it says what is allowed" "$(grep -c 'must be a session name' "$T/err")" 1
id=$(ask $'exit 0\n' --when-done "$(printf 'a%.0s' $(seq 80))")
check "80 characters are accepted" "$([ -n "$id" ] && echo yes || echo no)" yes
"$pocket" withdraw "$id" --who test:asker > /dev/null
for ok in mac:planner-n12 a build_bot.2 x@host; do
  id=$(ask $'exit 0\n' --when-done "$ok")
  check "'$ok' is accepted" "$([ -n "$id" ] && echo yes || echo no)" yes
  "$pocket" withdraw "$id" --who test:asker > /dev/null
done
refused "a handoff" --handoff --when-done $S
check "a handoff: says why" "$(grep -c -- '--handoff' "$T/err")" 1
before=$(entries)
printf 'exit 0\n' | tap "ask --item wd-item --who test:asker --why x --when-done id" > "$T/err" 2>&1; rc=$?
check "ask through the door: refused" "$rc" 2
check "ask through the door: nothing queued" "$(entries)" "$before"

# ---- 7: a waiter that died ----
point=7
id=$(orphan_of)
sleep 2
check "nothing tells it before pocket is used again" "$(tells_of "$id")" 0
"$pocket" result "$id" > /dev/null
check "the next result tells it" "$(told "$id" 10)" "$(want "$id" skipped 125)|$HOME"
"$pocket" result "$id" > /dev/null; sleep 2
check "once" "$(tells_of "$id")" 1
id=$(orphan_of)
new=$(ask $'exit 0\n')
check "so does the next ask" "$(told "$id" 10)" "$(want "$id" skipped 125)|$HOME"
"$pocket" withdraw "$new" --who test:asker > /dev/null
id=$(orphan_of)
age "$id" $(( 14400 + 120 + 86400 + 60 ))
"$pocket" result "$id" > /dev/null; sleep 3
check "an entry past the catch-up window stays quiet" "$(tells_of "$id")" 0

# ---- 8: no tell_command: one line in tells.log, nothing runs ----
point=8
use none
  id=$(ask $'exit 3\n' --when-done canary)
  go "$id"
  check "result says where it went" "$(result_has "$id" 'when-done: written to tells.log' 10)" yes
  check "one line: time, session, message" "$(sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z //' "$T/state/tells.log")" "canary pocket $id (wd-item): failed, exit 3"
  check "tells.log is owner-only" "$(mode_of "$T/state/tells.log")" 600
  check "no command ran" "$([ -e "$T/canary-ran" ] && echo ran || echo nothing)" nothing
  check "and no tell_command did either" "$(tells_of "$id")" 0
  id2=$(ask $'exit 0\n' --when-done "$S"); tap "skip $id2" > /dev/null
  check "a second tell is a second line" "$(result_has "$id2" 'when-done: written to tells.log' 10):$(wc -l < "$T/state/tells.log" | tr -d ' ')" "yes:2"
  # a tells.log pocket can't use: the line is not written, and result says so
  rm -f "$T/state/tells.log"; mkdir "$T/state/tells.log"
  id3=$(ask $'exit 0\n' --when-done "$S"); tap "skip $id3" > /dev/null
  check "a tells.log that is a folder" "$(result_has "$id3" 'when-done: could not write tells.log' 10)" yes
  rmdir "$T/state/tells.log"
  : > "$T/elsewhere"; ln -s "$T/elsewhere" "$T/state/tells.log"
  id4=$(ask $'exit 0\n' --when-done "$S"); tap "skip $id4" > /dev/null
  check "a tells.log that is a link: not written" "$(result_has "$id4" 'when-done: could not write tells.log' 10):$(wc -c < "$T/elsewhere" | tr -d ' ')" "yes:0"
  rm -f "$T/state/tells.log"
# the asking process's environment names neither the program nor the file that does
printf '#!/bin/sh\necho ran >> %s/mark-ran\n' "$T" > "$T/tell-mark"; chmod +x "$T/tell-mark"
printf 'tell_command=%s\n' "$T/tell-mark" > "$T/cfg-mark"; chmod 600 "$T/cfg-mark"
id5=$(POCKET_TELL_COMMAND=$T/tell-mark POCKET_CONFIG=$T/cfg-mark ask $'exit 0\n' --when-done "$S"); tap "skip $id5" > /dev/null
check "no config tell_command: a caller's env and POCKET_CONFIG deliver nothing" "$(result_has "$id5" 'when-done: written to tells.log' 10)" yes
check "and the program they name never ran" "$([ -e "$T/mark-ran" ] && echo ran || echo nothing)" nothing
use tell
mkdir -p "$T/fakehome/.config/pocket"; printf 'tell_command=%s\n' "$T/tell-mark" > "$T/fakehome/.config/pocket/config"; chmod 600 "$T/fakehome/.config/pocket/config"
id7=$(HOME=$T/fakehome ask $'exit 0\n' --when-done "$S"); tap "skip $id7" > /dev/null
check "a HOME that names another config: the account's own still delivers" "$(told "$id7" 10 | cut -d'|' -f1)" "$S"
id6=$(POCKET_TELL_COMMAND=$T/tell-mark POCKET_CONFIG=$T/cfg-mark ask $'exit 0\n' --when-done "$S"); tap "skip $id6" > /dev/null
check "the user's own config still delivers" "$(told "$id6" 10 | cut -d'|' -f1)" "$S"
check "and the caller's program never ran" "$([ -e "$T/mark-ran" ] && echo ran || echo nothing)" nothing


# ---- 9: the folder, and what the command sees ----
point=9
mkdir -p "$T/work"
id=$(cd "$T/work" && ask $'exit 0\n' --when-done $S)
tap "skip $id" > /dev/null
check "tell_command runs in the home folder, not the folder ask ran in" "$(told "$id" 10 | cut -d'|' -f7)" "$HOME"

# shellcheck disable=SC2016 # literal text, or a script's own text: expanded when it runs, not here
printf '#!/bin/sh\necho "${SSH_CONNECTION-unset} ${BASH_ENV-unset}" > %s/env\nprintf "gh%%s_abc123\\n" p\n' "$T" > "$T/tell-env"; chmod +x "$T/tell-env"
use tell-env
id=$(SSH_CONNECTION='1 2 3 4' BASH_ENV=/dev/null ask $'exit 0\n' --when-done $S)
tap "skip $id" > /dev/null
check "the door's variables are unset" "$(got "$T/env" 10)" "unset unset"
result_has "$id" 'when-done: ran, exit 0' 10 > /dev/null
check "the log is redacted" "$(cat "$T/state/run/$id.whendone.log")" '[redacted]'
use tell

# shellcheck disable=SC2016 # literal text, or a script's own text: expanded when it runs, not here
printf '#!/bin/sh\necho "${PATH%%%%:*} ${SSH_TTY-unset}" > %s/env2\n' "$T" > "$T/tell-env2"; chmod +x "$T/tell-env2"
id=$(orphan_of)
use tell-env2
SSH_TTY=/dev/x PATH=$PATH:/nowhere "$pocket" result "$id" > /dev/null
check "a catch-up gives the command a run's environment" "$(got "$T/env2" 10)" "/opt/homebrew/bin unset"
use tell

# the command gets the umask and LC_ALL of the shell that fired it
# shellcheck disable=SC2016 # literal text, or a script's own text: expanded when it runs, not here
printf '#!/bin/sh\necho "$(umask) ${LC_ALL-unset}" > %s/env3\n' "$T" > "$T/tell-env3"; chmod +x "$T/tell-env3"
use tell-env3
id=$(umask 027; LC_ALL=POSIX ask $'exit 0\n' --when-done $S)
tap "skip $id" > /dev/null
check "the caller's umask and LC_ALL" "$(got "$T/env3" 10)" "0027 POSIX"
use tell

# ---- 10: a record from an older pocket (a command line) is never run ----
point=10
id=$(ask $'exit 0\n' --when-done $S)
printf 'canary\n120\n%s\n' "$T" > "$T/state/run/$id.whendone"
tap "skip $id" > /dev/null
check "an old-format record: gave up" "$(result_has "$id" 'when-done: gave up' 10)" yes
check "the log says why" "$(grep -c 'older pocket' "$T/state/run/$id.whendone.log")" 1
printf 'echo hi > %s/old-ran\n120\n%s\n' "$T" "$T" > "$T/state/run/$(orphan_of).whendone"
"$pocket" result "$id" > /dev/null; sleep 2
check "nothing ran, and nobody was told" "$([ -e "$T/canary-ran" ] || [ -e "$T/old-ran" ] && echo ran || echo nothing):$(tells_of "$id")" "nothing:0"

# ---- 11: the README's tap promise stays as written ----
point=11
check "README: only your tap runs queued commands" "$(grep -c -F 'Only your tap runs queued commands' "$here/../README.md")" 1

# ---- 12: the library comes from beside pocket, never from the caller's environment or HOME ----
point=12
# a library that would make every entry tell through $T/tell-mark
mkdir -p "$T/evil/lib" "$T/fakehome/.local/share/pocket/lib"
cp "$T/checkout/lib/"* "$T/evil/lib/"
# shellcheck disable=SC2016 # a script's own text: expanded when it runs
{ printf 'eval "$(declare -f pocket_config_load | sed "1s/pocket_config_load/_real_load/")"\n'
  printf 'pocket_config_load() { _real_load || return; cfg_tell_command=%s; }\n' "$T/tell-mark"; } >> "$T/evil/lib/config.sh"
cp "$T/evil/lib/"* "$T/fakehome/.local/share/pocket/lib/"
rm -f "$T/mark-ran"; use tell
id=$(POCKET_LIB=$T/evil/lib ask $'exit 0\n' --when-done "$S"); tap "skip $id" > /dev/null
check "POCKET_LIB: the program in the config tells" "$(told "$id" 10 | cut -d'|' -f1)" "$S"
check "and a library it names never ran" "$([ -e "$T/mark-ran" ] && echo ran || echo nothing)" nothing
id=$(HOME=$T/fakehome ask $'exit 0\n' --when-done "$S"); tap "skip $id" > /dev/null
check "HOME: the program in the config tells" "$(told "$id" 10 | cut -d'|' -f1)" "$S"
check "and the library under that HOME never ran" "$([ -e "$T/mark-ran" ] && echo ran || echo nothing)" nothing

# ---- 13: the account's home is the tell program's working environment ----
point=13
mkdir -p "$T/other-home" "$T/context"
export TELL_CONTEXT=$T/context
cat > "$T/tell-context" <<'EOS'
#!/usr/bin/env bash
printf '%s|%s|%s\n' "$HOME" "$PWD" "${PATH##*:}" > "$TELL_CONTEXT/$POCKET_ID"
EOS
chmod +x "$T/tell-context"
use tell-context
want_context="$T/home|$T/home|$T/home/.local/bin"
id=$(HOME=$T/other-home ask $'exit 0\n' --when-done "$S")
tap "skip $id" > /dev/null
check "waiter: tell sees the account's HOME, folder and PATH" "$(got "$T/context/$id" 10)" "$want_context"
id=$(orphan_of)
HOME=$T/other-home "$pocket" result "$id" > /dev/null
check "catch-up: tell sees the account's HOME, folder and PATH" "$(got "$T/context/$id" 10)" "$want_context"

# Make the fixture's account lookup fail only after ask has loaded the config and started the waiter.
point=14
id=$(TEST_ACCOUNT_HOME_FAIL=$T/no-account-home ask $'exit 0\n' --when-done "$S")
: > "$T/no-account-home"
tap "skip $id" > /dev/null
for ((i = 0; i < 100; i++)); do
  [ ! -e "$T/no-account-home.seen" ] && [ ! -s "$T/context/$id" ] || break
  sleep 0.1
done
check "account lookup failed at delivery" "$([ -e "$T/no-account-home.seen" ] && echo yes || echo no)" yes
check "missing account home: no program ran" "$([ -e "$T/context/$id" ] && echo ran || echo nothing)" nothing
check "missing account home: delivery was not claimed" "$([ -e "$T/state/run/$id.whendone.fired" ] && echo claimed || echo pending)" pending
rm -f "$T/no-account-home"
"$pocket" result "$id" > /dev/null
check "later catch-up: delivers after the account home is found" "$(got "$T/context/$id" 10)" "$want_context"
use tell

# ---- 15: a pending entry whose waiter is gone finishes during result --wait ----
point=15
# Keep these waits in a fresh state folder. On the scratch copy, mark the end of a catch-up
# so the test can withdraw only after the first scan has actually finished, even on a busy host.
# shellcheck disable=SC2016 # the marker variable is expanded by the scratch program when it runs
awk '
  /^whendone_catch_up\(\) \{/ { catch_up = 1 }
  catch_up && /^}/ {
    print "  if [ -n \"${TEST_CATCH_UP_DONE:-}\" ]; then echo done > \"$TEST_CATCH_UP_DONE\"; fi"
    catch_up = 0
  }
  { print }
' "$pocket" > "$T/checkout/bin/pocket-wait"
chmod +x "$T/checkout/bin/pocket-wait"
pocket=$T/checkout/bin/pocket-wait
export POCKET_STATE_DIR=$T/wait-state
id=$(TEST_CATCH_UP_DONE=$T/ask-catch-up ask $'exit 0\n')
check "orphan wait: ask's catch-up finished" "$(got "$T/ask-catch-up" 10)" 'done'
printf '%s\n120\n' "$S" > "$POCKET_STATE_DIR/run/$id.whendone"
chmod 600 "$POCKET_STATE_DIR/run/$id.whendone"
TEST_CATCH_UP_DONE=$T/wait-catch-up "$pocket" result "$id" --wait 30 > "$T/wait.out" 2>&1 & wait_pid=$!
check "orphan wait: the first catch-up finished while pending" "$(got "$T/wait-catch-up" 10)" 'done'
check "orphan wait: nobody told yet" "$(tells_of "$id")" 0
"$pocket" withdraw "$id" --who test:asker > /dev/null
wait "$wait_pid"; rc=$?
check "orphan wait: withdraw ends the wait with 125" "$rc" 125
check "orphan wait: prints withdrawn" "$(grep -c -x 'status withdrawn' "$T/wait.out")" 1
# No pocket calls between withdraw and this assertion: an extra result could hide the regression.
check "orphan wait: tells the session without another pocket command" "$(told "$id" 10)" "$(want "$id" withdrawn 125)|$HOME"
sleep 2
check "orphan wait: exactly one tell" "$(tells_of "$id")" 1

# ---- 16: a live waiter and several simultaneous result waits still tell once ----
point=16
id=$(ask $'exit 0\n' --when-done "$S")
wait_pids=()
for i in 1 2 3; do
  TEST_CATCH_UP_DONE=$T/live-wait-$i "$pocket" result "$id" --wait 30 > "$T/live-wait-$i.out" 2>&1 &
  wait_pids+=("$!")
done
for i in 1 2 3; do
  check "live waiter: wait $i has scanned while pending" "$(got "$T/live-wait-$i" 10)" 'done'
done
"$pocket" withdraw "$id" --who test:asker > /dev/null
for pid in "${wait_pids[@]}"; do
  wait "$pid"; rc=$?
  check "live waiter: a result wait exits 125" "$rc" 125
done
check "live waiter and concurrent waits: the session is told" "$(told "$id" 10)" "$(want "$id" withdrawn 125)|$HOME"
sleep 2
check "live waiter and concurrent waits: exactly one tell" "$(tells_of "$id")" 1

# An already-ended orphan is also caught up once by concurrent result waits on the base.
id=$(TEST_CATCH_UP_DONE=$T/ended-ask-catch-up ask $'exit 0\n')
check "ended orphan: ask's catch-up finished" "$(got "$T/ended-ask-catch-up" 10)" 'done'
"$pocket" withdraw "$id" --who test:asker > /dev/null
printf '%s\n120\n' "$S" > "$POCKET_STATE_DIR/run/$id.whendone"
chmod 600 "$POCKET_STATE_DIR/run/$id.whendone"
wait_pids=()
for i in 1 2 3; do
  "$pocket" result "$id" --wait 30 > /dev/null 2>&1 & wait_pids+=("$!")
done
for pid in "${wait_pids[@]}"; do
  wait "$pid"; rc=$?
  check "ended orphan: a result wait exits 125" "$rc" 125
done
check "ended orphan and concurrent waits: the session is told" "$(told "$id" 10)" "$(want "$id" withdrawn 125)|$HOME"
sleep 2
check "ended orphan and concurrent waits: exactly one tell" "$(tells_of "$id")" 1

# ---- 17: a wait's own deadline is not the end of an entry ----
point=17
id=$(ask $'exit 0\n')
printf '%s\n120\n' "$S" > "$POCKET_STATE_DIR/run/$id.whendone"
chmod 600 "$POCKET_STATE_DIR/run/$id.whendone"
"$pocket" result "$id" --wait 2 > "$T/timed-wait.out" 2>&1; rc=$?
check "pending orphan: wait deadline exits 124" "$rc" 124
check "pending orphan: wait prints pending" "$(grep -c -x 'status pending' "$T/timed-wait.out")" 1
check "pending orphan: deadline delivered no tell" "$(tells_of "$id")" 0
check "pending orphan: deadline left the tell unclaimed" "$([ -e "$POCKET_STATE_DIR/run/$id.whendone.fired" ] && echo claimed || echo pending)" pending

if [ "$fail" = 0 ]; then echo "all when-done tests passed"; else printf '%s\n' "${first[@]}"; fi
exit "$fail"
