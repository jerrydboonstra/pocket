#!/usr/bin/env bash
# Canary tests: a recognisable fake secret is planted, and pocket must not copy it anywhere it has no business: stdout,
# stderr, the files it keeps, the push, or the arguments and environment of a process it starts. The one allowed place for
# a queued command is its own text: <id>.cmd, the card, show and text, and the `bash -c <command>` that runs it.
# ssh is a stub; every other tool pocket calls is wrapped by one that records its arguments and environment first.
# Run with: bash tests/test-canary.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX); trap 'rm -rf "$T"' EXIT
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
# held <canary> <file or folder>...: how many lines of them hold it; the line itself is never printed. It reads regular
# files only, hidden ones included, so a named pipe left in a folder cannot block it; a missing path counts 0, quietly.
held() { local c=$1; shift; find "$@" -type f -exec grep -a -F -e "$c" {} + 2>/dev/null | wc -l | tr -d ' '; }
# queue_holders <canary> <queue folder>: the names, relative to the queue, of the regular files holding it
queue_holders() { local c=$1; (cd "$2" && find . -type f -exec grep -l -a -F -e "$c" {} + 2>/dev/null | tr '\n' ' '); }
some() { if [ -s "$1" ]; then echo some; else echo none; fi; }
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny
unset PHONE_NOTIFY
export POCKET_NOTIFY=command POCKET_NOTIFY_HOST=notify-host POCKET_NOTIFY_COMMAND=$T/notify POCKET_SHORTCUT_NAME='Test Door'
cat > "$T/ssh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$SEEN/sent.argv"
env >> "$SEEN/sent.env"
cat >> "$SEEN/sent.stdin"
if [ -n "${STUB_ERR:-}" ]; then cat "$STUB_ERR" >&2; exit 255; fi
STUB
chmod +x "$T/ssh"
export POCKET_NOTIFY_SSH=$T/ssh
mkdir -p "$T/wrap"
wrap_tool() {
  local tool=$1 real strip=
  real=$(command -v "$tool") || return 0
  # The rm wrapper takes its own folder off PATH, every copy and in order, just before it runs the rm it found. An rm
  # check ahead of it (Claude's, in a session) looks for the next rm on PATH and must not find this wrapper again. Shell
  # builtins only, so no wrapped tool adds a line to $SEEN/tools.
  # shellcheck disable=SC2016 # the single quotes keep the text for the wrapper file
  if [ "$tool" = rm ]; then strip="w='$T/wrap'; p=:\$PATH:; "'while case $p in *":$w:"*) :;; *) false;; esac; do p=${p%%":$w:"*}:${p#*":$w:"}; done; p=${p#:}; PATH=${p%:}; export PATH; '; fi
  # shellcheck disable=SC2016 # the single quotes keep $* and $SEEN for the file written
  printf '#!/bin/sh\n{ printf "argv %%s %%s\\n" %s "$*"; %s; } >> "$SEEN/tools"\n%sexec %s "$@"\n' "$tool" "$(command -v env)" "$strip" "$real" > "$T/wrap/$tool"
  chmod +x "$T/wrap/$tool"
}

# Reproduce an rm check that searches PATH again. Count only the one delete through the test's own wrapper, with the
# wrapper's folder first on PATH, not on it, twice, and in the middle.
mkdir -p "$T/rm-check"
cat > "$T/rm-check/rm" <<'RM_CHECK'
#!/bin/sh
printf 'called\n' >> "$SEEN/rm-check"
round=$(( ${RM_CHECK_ROUND:-0} + 1 ))
if [ "$round" -ge 20 ]; then echo 'stand-in rm check gave up after 20 rounds' >&2; exit 1; fi
export RM_CHECK_ROUND=$round
IFS=:
set -f
for dir in $PATH; do
  next=${dir:-.}/rm
  [ "$next" != "$0" ] && [ -f "$next" ] && [ -x "$next" ] || continue
  exec "$next" "$@"
done
exit 1
RM_CHECK
chmod +x "$T/rm-check/rm"
# Leave the caller's real rm check on PATH. A final /bin gives that check a successor even if it occurs twice.
probe_path=$T/rm-check:$PATH:/bin
PATH=$probe_path wrap_tool rm
rm_probe() {
  local name=$1 path=$2 d=$T/rm-probe-$1
  mkdir -p "$d"; : > "$d/victim"
  PATH=$path SEEN=$d "$T/wrap/rm" -f "$d/victim" > "$d/out" 2>&1
  check "rm check, wrapper $name: the wrapped delete succeeds" "$?" 0
  check "rm check, wrapper $name: the stand-in was called" "$(some "$d/rm-check")" some
  check "rm check, wrapper $name: the wrapper was entered once for this delete" "$(grep -c '^argv rm ' "$d/tools")" 1
  check "rm check, wrapper $name: the requested file is gone" "$([ ! -e "$d/victim" ] && echo gone)" gone
}
rm_probe first "$T/wrap:$probe_path"
rm_probe absent "$probe_path"
rm_probe twice "$T/wrap:$probe_path:$T/wrap"
rm_probe middle "$T/rm-check:$T/wrap:$PATH:/bin"

# Both actual search helpers must ignore a FIFO while finding the regular files, including a dotfile. Run each in its
# own process group so a blocked grep and its pipeline are stopped at five seconds on both macOS and Linux.
mkdir -p "$T/search-probe"
probe_canary=CANARY-search-probe
printf '%s\n' "$probe_canary" > "$T/search-probe/visible"
printf '%s\n' "$probe_canary" > "$T/search-probe/.hidden"
mkfifo "$T/search-probe/pipe"
declare -f held queue_holders > "$T/search-functions"
bounded_search() {
  python3 -I - "$BASH" "$T/search-functions" "$@" <<'PY'
import os
import signal
import subprocess
import sys

bash, functions, helper, *args = sys.argv[1:]
child = subprocess.Popen([bash, '-c', '. "$1"; shift; "$@"', '_', functions, helper, *args],
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True)
try:
    out, err = child.communicate(timeout=5)
except subprocess.TimeoutExpired:
    try:
        os.killpg(child.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    child.communicate()
    print('timed out after 5 seconds')
    sys.exit(1)
if child.returncode:
    print(f'exit {child.returncode}: {err.strip()}')
    sys.exit(1)
print(' '.join(sorted(out.split())) if helper == 'queue_holders' else out.strip())
PY
}
check "held: FIFO ignored, both regular files counted within 5 seconds" "$(bounded_search held "$probe_canary" "$T/search-probe")" 2
check "queue search: FIFO ignored, both regular file names found within 5 seconds" "$(bounded_search queue_holders "$probe_canary" "$T/search-probe")" './.hidden ./visible'

# From here on every delete meets the stand-in rm check first, on every host, as it meets Claude's check in a session.
export PATH=$T/rm-check:$PATH
for tool in awk cat chmod cut date dirname find grep head id ln mkdir mkfifo mktemp mv od pkill rm sed sha256sum shasum sleep tail tr uname wc; do
  wrap_tool "$tool"
done
# a fresh queue and a fresh record of what left pocket
fresh() { export SEEN=$T/$1/seen POCKET_STATE_DIR=$T/$1/state; mkdir -p "$SEEN" "$POCKET_STATE_DIR"; : > "$SEEN/out"; }
ask() { printf '%s' "$1" | PATH=$T/wrap:$PATH "$pocket" ask --item canary-item --who test:asker --why "canary" 2>>"$SEEN/out"; }
local_() { PATH=$T/wrap:$PATH "$pocket" "$@"; }                                                   # from a shell
tap() { PATH=$T/wrap:$PATH SSH_ORIGINAL_COMMAND=$1 SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door; }   # from the phone

# 1: a queued command that holds the canary: its text is where it may be, and nowhere else
fresh queued
C=CANARY-not-a-real-secret-7f3a
id=$(ask ": $C; env > $T/queued/child.env; ps -ww -o args= -p \$PPID > $T/queued/parent.argv"$'\n')
check "queued: an id and nothing else on stdout" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$id")" 1
check "Full command shows the command (the card is two lines)" "$(tap "full $id" | grep -c -F $C)" 1
check "the card does not" "$(tap "card $id" | grep -c -F $C)" 0
check "show shows it" "$(local_ show "$id" | grep -c -F $C)" 1
check "text shows it" "$(tap "text $id" | grep -c -F $C)" 1
hash=$(tap "hash $id" 2>>"$SEEN/out")
tap "run $id $hash" >>"$SEEN/out" 2>&1
local_ result "$id" >>"$SEEN/out" 2>&1
check "the run happened (the child's environment was recorded)" "$(some "$T/queued/child.env")" some
check "rm check: the stand-in was called during the run" "$(some "$SEEN/rm-check")" some
check "no work folder or temporary file is left in the run folder" "$(find "$POCKET_STATE_DIR/run" \( -name "$id.work.*" -o -name 'tmp.*' \) | wc -l | tr -d ' ')" 0
check "the notification was sent" "$(some "$SEEN/sent.argv") $(some "$SEEN/sent.stdin")" "some some"
check "tools were recorded" "$([ "$(grep -c '^argv ' "$SEEN/tools")" -gt 20 ] && echo some)" some
check "notification text: no canary" "$(held $C "$SEEN/sent.stdin")" 0
check "arguments of the notify call: no canary" "$(held $C "$SEEN/sent.argv")" 0
check "environment of the notify call: no canary" "$(held $C "$SEEN/sent.env")" 0
check "arguments and environment of every other tool pocket started: no canary" "$(held $C "$SEEN/tools")" 0
check "the run's child environment: no canary" "$(held $C "$T/queued/child.env")" 0
check "pocket's own process arguments during the run: no canary" "$(some "$T/queued/parent.argv") $(held $C "$T/queued/parent.argv")" "some 0"
check "stderr of ask, the run's report and result: no canary" "$(held $C "$SEEN/out")" 0
check "in the queue, only the command's own file holds it" "$(queue_holders "$C" "$POCKET_STATE_DIR")" "./run/$id.cmd "

# 2: a secret a command prints: neither the run's report, the kept output nor result holds it
fresh printed
S="gh""p_CANARYfakefakefakefake1234"
printf '%s\n' "$S" > "$T/printed/secret"
id=$(ask "cat $T/printed/secret; cat $T/printed/secret >&2"$'\n')
hash=$(tap "hash $id")
tap "run $id $hash" >>"$SEEN/out" 2>&1
local_ result "$id" >>"$SEEN/out" 2>&1
check "the command ran and its output was kept, redacted" "$(grep -c -F '[redacted]' "$POCKET_STATE_DIR/run/$id.out")" 2
check "a printed secret: not in the run's report or result" "$(held "$S" "$SEEN/out")" 0
check "a printed secret: not in the queue's files" "$(held "$S" "$POCKET_STATE_DIR")" 0
check "a printed secret: not in the arguments or environment of a tool" "$(held "$S" "$SEEN/tools")" 0

# 3: a command that holds a secret-looking value is refused, and the value goes nowhere
fresh refused
out=$(ask "echo $S"$'\n'); rc=$?
printf '%s\n' "$out" >> "$SEEN/out"
check "a secret in the command: refused" "$rc" 2
check "refused: tools were recorded, and the queue folder is there" "$(some "$SEEN/tools") $([ -d "$POCKET_STATE_DIR/run" ] && echo there)" "some there"
check "refused: nothing stored" "$(find "$POCKET_STATE_DIR" -type f -name '*.cmd' | wc -l | tr -d ' ')" 0
check "refused: no notification" "$(some "$SEEN/sent.argv")" none
check "refused: not on stdout or stderr" "$(held "$S" "$SEEN/out")" 0
check "refused: not in any file left in the queue" "$(held "$S" "$POCKET_STATE_DIR")" 0
check "refused: not in the arguments or environment of a tool" "$(held "$S" "$SEEN/tools")" 0

# 4: a notify command whose error holds a secret: ask says it failed without repeating the secret
fresh failed
printf 'send failed: token %s rejected\n' "$S" > "$T/failed/err"
id=$(STUB_ERR=$T/failed/err ask $'echo fine\n')
local_ result "$id" >>"$SEEN/out" 2>&1
check "the failed notification is reported" "$(grep -c 'the notification was not sent' "$SEEN/out")" 1
check "a failed notification: the secret is not on stderr or in result" "$(held "$S" "$SEEN/out")" 0
check "a failed notification: the secret is not in the queue's files" "$(held "$S" "$POCKET_STATE_DIR")" 0

# 5: the error is cut at 200 bytes: a long token with no prefix, across the cut, leaves no piece behind
fresh cut
L=CANARY$(printf 'a%.0s' {1..40})
{ printf 'word %.0s' {1..36}; printf '%s\n' "$L"; } > "$T/cut/err"
id=$(STUB_ERR=$T/cut/err ask $'echo fine\n')
local_ result "$id" >>"$SEEN/out" 2>&1
check "the kept line says the notification failed" "$(grep -c 'NOT sent' "$SEEN/out")" 1
check "a token across the cut: no piece on stderr or in result" "$(held CANARYaaaa "$SEEN/out")" 0
check "a token across the cut: no piece in the queue's files" "$(held CANARYaaaa "$POCKET_STATE_DIR")" 0

# 6: a secret in --why, --does or --label is refused as one in the command is, with one line naming the flag
L12="xox""b-canary1"                    # a label is 12 characters at most
for case_ in "why $S" "does $S" "label $L12"; do
  flag=${case_%% *} value=${case_#* }
  fresh "flag-$flag"
  args=(--why plain)
  if [ "$flag" = why ]; then args=(--why "$value"); else args+=("--$flag" "$value"); fi
  out=$(printf 'echo fine\n' | PATH=$T/wrap:$PATH "$pocket" ask --item canary-item --who test:asker "${args[@]}" 2>&1); rc=$?
  printf '%s\n' "$out" >> "$SEEN/out"
  check "a secret in --$flag: refused" "$rc" 2
  check "--$flag: one line naming the flag" "$(wc -l < "$SEEN/out" | tr -d ' ') $(grep -c -e "--$flag looks like it holds a secret" "$SEEN/out")" "1 1"
  check "--$flag: tools were recorded" "$(some "$SEEN/tools")" some
  check "--$flag: nothing queued" "$(find "$POCKET_STATE_DIR" -type f \( -name '*.cmd' -o -name '*.meta' \) | wc -l | tr -d ' ')" 0
  check "--$flag: no notification" "$(some "$SEEN/sent.argv")" none
  check "--$flag: the value is not on stdout or stderr" "$(held "$value" "$SEEN/out")" 0
  check "--$flag: not in any file left in the queue" "$(held "$value" "$POCKET_STATE_DIR")" 0
  check "--$flag: not in the arguments or environment of a tool" "$(held "$value" "$SEEN/tools")" 0
done
# 7: pocket push's two keys go to curl on its standard input and nowhere else
UKEY=FAKEuserkey-canary-4c1d AKEY=FAKEapptoken-canary-9e2b
mkdir -p "$T/keys"
printf '%s\n' "$UKEY" > "$T/keys/user"; printf '%s\n' "$AKEY" > "$T/keys/app"
# shellcheck disable=SC2016 # the dollar signs are for the file written
printf '#!/bin/sh\nread -r k < "$1"\nprintf "%%s\\n" "$k"\n' > "$T/keys/cmd"
cat > "$T/wrap/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$SEEN/curl.argv"
env >> "$SEEN/curl.env"
cat >> "$SEEN/curl.stdin"
printf '\n%s' "${STUB_CODE:-200}"
STUB
chmod +x "$T/keys/cmd" "$T/wrap/curl"
export POCKET_PUSH_USER_KEY_COMMAND="$T/keys/cmd $T/keys/user" POCKET_PUSH_APP_TOKEN_COMMAND="$T/keys/cmd $T/keys/app"
# keys <name>: what each key reached, after the case named
keys() {
  local k
  for k in "$UKEY" "$AKEY"; do
    check "$1: a key is in curl's standard input" "$(held "$k" "$SEEN/curl.stdin")" 1
    check "$1: and in no argument or environment of curl" "$(held "$k" "$SEEN/curl.argv" "$SEEN/curl.env")" 0
    check "$1: nor of another tool pocket started" "$(held "$k" "$SEEN/tools")" 0
    check "$1: not on stdout or stderr" "$(held "$k" "$SEEN/out")" 0
    check "$1: not in any file of the queue" "$(held "$k" "$POCKET_STATE_DIR")" 0
  done
}
fresh push
local_ push T M 0 https://example.org/x Open html >>"$SEEN/out" 2>&1; rc=$?
check "push: sent" "$rc" 0
check "push: tools were recorded" "$(some "$SEEN/tools")" some
keys push
fresh push-refused
STUB_CODE=400 local_ push T M >>"$SEEN/out" 2>&1
keys "a refused push"
fresh push-card
id=$(POCKET_NOTIFY=pushover POCKET_NOTIFY_HOST='' ask $'echo fine\n')
local_ result "$id" >>"$SEEN/out" 2>&1
check "the card: sent" "$(grep -c '^push: sent' "$SEEN/out")" 1
keys "the card"
# the push a stopped run sends goes the same way, from this computer
fresh push-stopped
id=$(POCKET_NOTIFY=pushover POCKET_NOTIFY_HOST='' ask $'sleep 5\n')
hash=$(tap "hash $id")
rm -f "$SEEN/curl.stdin" "$SEEN/curl.argv" "$SEEN/curl.env"   # the ask's own push is checked above; these are the stop's
PHONE_RUN_LIMIT=1 POCKET_KILL_GRACE=1 POCKET_NOTIFY=pushover POCKET_NOTIFY_HOST='' tap "run $id $hash" >>"$SEEN/out" 2>&1
check "a stopped run's push: sent by curl with its line" "$(grep -c 'stopped at the run limit (1 s), not finished' "$SEEN/curl.stdin")" 1
keys "a stopped run's push"
# 8: each token shape on its own, printed and held. The canaries are put together here so the file holds no token.
# fill <n>: n letters and digits
fill() { local f=CANARYfakeCANARYfakeCANARYfakeCANARYfake0; printf '%s' "${f:0:$1}"; }
shapes=(gho ghu ghs ghr github_pat glpat akia)
# shape <name> <n>: a canary of that shape with n characters after its prefix
shape() {
  case $1 in
    gh?) printf '%s' "gh""${1#gh}_$(fill "$2")" ;;
    github_pat) printf '%s' "github""_pat_$(fill "$2")" ;;
    glpat) printf '%s' "glp""at-$(fill "$2")" ;;
    akia) printf '%s' "AK""IA$(fill "$2" | tr '[:lower:]' '[:upper:]')" ;;
  esac
}
# the length after each prefix: the shortest the shape matches (held), and a longer one (printed; an AKIA id is always 16).
# All are under 40, so the long-token rule cannot be what catches them.
least() { case $1 in gh?) echo 36 ;; github_pat) echo 22 ;; glpat) echo 20 ;; akia) echo 16 ;; esac; }
longer() { case $1 in gh?) echo 38 ;; github_pat) echo 30 ;; glpat) echo 26 ;; akia) echo 16 ;; esac; }
fresh shapes
for n in "${shapes[@]}"; do printf '%s\n' "$(shape "$n" "$(longer "$n")")" > "$T/shapes/$n"; done
id=$(ask "cd $T/shapes && head -n 1 ${shapes[*]}"$'\n')
hash=$(tap "hash $id")
tap "run $id $hash" >>"$SEEN/out" 2>&1
local_ result "$id" >>"$SEEN/out" 2>&1
for n in "${shapes[@]}"; do
  S=$(shape "$n" "$(longer "$n")")
  check "printed $n: the kept output has [redacted] in its place" "$(grep -A1 -F "==> $n <==" "$POCKET_STATE_DIR/run/$id.out" | tail -n 1)" '[redacted]'
  check "printed $n: not in the run's report, result or queue" "$(held "$S" "$SEEN/out" "$POCKET_STATE_DIR")" 0
done
for n in "${shapes[@]}"; do
  fresh "held-$n"
  S=$(shape "$n" "$(least "$n")")
  out=$(ask "echo $S"$'\n' 2>&1); rc=$?
  printf '%s\n' "$out" >> "$SEEN/out"
  check "a held $n: refused" "$rc" 2
  check "a held $n: nothing queued, no notification" "$(find "$POCKET_STATE_DIR" -type f -name '*.cmd' | wc -l | tr -d ' ') $(some "$SEEN/sent.argv")" "0 none"
  check "a held $n: not on stdout or stderr" "$(held "$S" "$SEEN/out")" 0
done

exit $fail
