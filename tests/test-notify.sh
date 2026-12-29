#!/usr/bin/env bash
# Tests for the notification pocket ask sends. No network and no Pushover value: ssh is a stub that runs the real
# remote command string locally, in a fake home whose notify.sh records its arguments.
# Run with: bash tests/test-notify.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
# shellcheck source=tests/helpers/assembled.bash
. "$here/helpers/assembled.bash"
src=$(assembled_pocket "$pocket") || exit 1   # the whole source, for the checks that read its text
T=$(mktemp -d /tmp/pocket.XXXXXX); trap 'rm -rf "$T"' EXIT
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
export POCKET_STATE_DIR=$T/state
unset PHONE_NOTIFY
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny   # the repo's lib; no config or deny file of your own
H=$T/home; mkdir -p "$H/bin" "$T/bin"
cat > "$H/bin/notify" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' "$@" > "$NOTIFY_RECORD"     # NUL-separated: a message with newlines is still one argument
printf '%s\n' "${NOTIFY_KEYS-unset}" > "$NOTIFY_RECORD.keys"
[ -f "$HOME/stub.err" ] && cat "$HOME/stub.err" >&2
exit "$(cat "$HOME/stub.rc" 2>/dev/null || echo 0)"
STUB
chmod +x "$H/bin/notify"
# the values these assertions read: a notify command on a notify host, and the shortcut's name
export POCKET_NOTIFY=command POCKET_NOTIFY_HOST=notify-host POCKET_SHORTCUT_NAME='Test Door'
export POCKET_NOTIFY_COMMAND=$H/bin/notify
cat > "$T/bin/ssh" <<'STUB'
#!/usr/bin/env bash
# records its argv and stdin, then runs the last argument (the remote command) in the fake home, as sshd would
printf '%s\n' "$@" > "$SSH_ARGV"
[ -n "${STUB_SLEEP:-}" ] && sleep "$STUB_SLEEP"
if [ -n "${STUB_FAIL:-}" ]; then echo "ssh: connect to host notify-host port 22: Connection refused" >&2; exit 255; fi
cmd=${!#}
tee "$SSH_STDIN" | HOME=$FAKE_HOME NOTIFY_RECORD=$NOTIFY_RECORD "${STUB_SHELL:-bash}" -c "$cmd"   # STUB_SHELL: the notify host's login shell
STUB
chmod +x "$T/bin/ssh"
export POCKET_NOTIFY_SSH=$T/bin/ssh FAKE_HOME=$H NOTIFY_RECORD=$T/notify.args SSH_ARGV=$T/ssh.argv SSH_STDIN=$T/ssh.stdin
# macOS's bash 3.2 now and then prints this on stderr as pocket starts a background step, in ask before the id
STRAY=': child setpgid \([0-9]+ to [0-9]+\): Operation not permitted$'
err_lines() { grep -a -v -E -e "$STRAY" "$T/err"; }   # what pocket itself wrote there
ask() { printf '%s' "$1" | "$pocket" ask --item "${3:-notify-item}" --who "${4:-test:asker}" --why "$2"; }
# the notify command's recorded arguments: how many, and the Nth whole, newlines included
argc() { tr -cd '\000' < "$T/notify.args" | wc -c | tr -d ' '; }
arg() { local i=0 a; while IFS= read -r -d '' a; do i=$((i + 1)); [ "$i" -eq "$1" ] && printf '%s' "$a"; done < "$T/notify.args"; }
# the push's footer for who and item, given as they should arrive (escaped), and the message with its time made fixed
footer() { printf 'Go runs it · Skip drops it\n%s · %s · TIME' "$1" "$2"; }
msg() { arg 2 | sed -E 's/ · [0-9]{2}:[0-9]{2}$/ · TIME/'; }
# askf <why> [flags...]: an ask with the new flags
askf() { local why=$1; shift; printf 'echo f\n' | "$pocket" ask --item flag-item --who test:asker --why "$why" "$@"; }
queued() { find "$T/state/run" -name '*.cmd' -o -name '*.meta' | wc -l | tr -d ' '; }
html_text() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

# 1: the notification
id=$(ask $'echo UNIQUE-CMD-MARKER\n' "needs a look")
check "ask prints the id" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$id")" 1
check "the notify command runs with NOTIFY_KEYS unset: pocket sets no key source for it" "$(cat "$T/notify.args.keys")" unset
check "pocket names no NOTIFY_KEYS" "$(grep -c 'NOTIFY_KEYS' "$src")" 0
check "notify.sh got six arguments" "$(argc)" 6
# an ask with no new flags (an older caller): the title is --why, and no body line repeats it
check "title is the why" "$(arg 1)" "needs a look"
check "message is the footer alone" "$(msg)" "$(footer test:asker notify-item)"
check "and no trailing newline: its two lines hold one newline" "$(arg 2 | wc -l | tr -d ' ')" 1
check "the time is the time of day" "$(arg 2 | tail -1 | grep -c -E ' · ([01][0-9]|2[0-3]):[0-5][0-9]$')" 1
check "no bold line, no repeat of the why" "$(arg 2 | grep -c -E '<b>|needs a look')" 0
check "no grey, no italics, no other markup" "$(arg 2 | grep -c '<')" 0
check "the old title and step line are gone" "$(tr '\000' '\n' < "$T/notify.args" | grep -c -E 'approve a command|Tap Go to run it')" 0
check "priority" "$(arg 3)" 0
check "link opens the shortcut at the entry" "$(arg 4)" "shortcuts://run-shortcut?name=Test%20Door&input=text&text=$id"
check "link title" "$(arg 5)" "Open in Test Door"
check "the sixth argument asks for html" "$(arg 6)" html
# 2: no command text anywhere that leaves the Mac
check "the command text is not in the notification" "$(grep -a -c UNIQUE-CMD-MARKER "$T/notify.args")" 0
check "the command text is not on ssh's stdin" "$(grep -c UNIQUE-CMD-MARKER "$T/ssh.stdin")" 0
check "the command text is not on ssh's argument list" "$(grep -c UNIQUE-CMD-MARKER "$T/ssh.argv")" 0
check "ssh goes to the notify host" "$(grep -c '^notify-host$' "$T/ssh.argv")" 1
check "ssh is batch mode" "$(grep -c '^BatchMode=yes$' "$T/ssh.argv")" 1

# 2a: a handoff's push carries no command either: only its id, and Copy and Skip where an ask has Go and Skip
hid=$(printf 'sudo echo UNIQUE-HANDOFF-MARKER\n' | "$pocket" ask --handoff --item notify-item --who test:asker --why "hand it over")
check "a handoff: the command text is not in the notification" "$(grep -a -c UNIQUE-HANDOFF-MARKER "$T/notify.args")" 0
check "a handoff: the command text is not on ssh's stdin" "$(grep -c UNIQUE-HANDOFF-MARKER "$T/ssh.stdin")" 0
check "a handoff: the command text is not on ssh's argument list" "$(grep -c UNIQUE-HANDOFF-MARKER "$T/ssh.argv")" 0
check "a handoff: the message names Copy and Skip, and that it needs the current Shortcut" "$(msg)" "$(printf 'Copy puts it on your clipboard · Skip drops it\nNeeds the current Pocket Shortcut\n%s · %s · TIME' test:asker notify-item)"
check "a handoff: the link opens the shortcut at its id" "$(arg 4)" "shortcuts://run-shortcut?name=Test%20Door&input=text&text=$hid"

# 2b: &, < and > in the why arrive escaped, so the html card shows them as text
ask $'echo UNIQUE-CMD-MARKER\n' 'a<b>c & d &amp; e' >/dev/null
check "the title is plain text, as written" "$(arg 1)" 'a<b>c & d &amp; e'
askf 'a<b>c & d &amp; e' --does 'plain' >/dev/null
check "&, < and > in the why under --does are escaped" "$(msg)" "<b>a&lt;b&gt;c &amp; d &amp;amp; e</b>
$(footer test:asker flag-item)"
ask $'echo UNIQUE-CMD-MARKER\n' 'a<b>c' >/dev/null
check "that push was sent" "$(argc)" 6
check "the command text is in no argument of an escaped push" "$(grep -a -c UNIQUE-CMD-MARKER "$T/notify.args")" 0

# 3: the why line is data, never shell: quotes, $(), backticks and a leading dash arrive as plain text
for why in 'x"; touch '"$T"'/pwn; "' 'a $(touch '"$T"'/pwn) b' 'c `touch '"$T"'/pwn` d' "e'; touch $T/pwn; '" '-n --help' 'f | g & h > '"$T"'/pwn'; do
  id=$(ask $'echo hi\n' "$why")
  check "why arrives literally: ${why:0:20}" "$(arg 1)" "$why"
  askf plain --does "$why" >/dev/null
  check "does arrives literally, as the title: ${why:0:20}" "$(arg 1)" "$why"
  askf "$why" --does plain >/dev/null
  check "why under --does arrives literally: ${why:0:20}" "$(arg 2 | head -1)" "<b>$(html_text "$why")</b>"
  id=$(ask $'echo hi\n' "$why")
  check "why not on ssh's argument list: ${why:0:20}" "$(grep -c -F -e "$why" "$T/ssh.argv")" 0
done
check "nothing ran" "$([ -e "$T/pwn" ] && echo ran || echo clean)" clean
want_remote='IFS= read -r t; IFS= read -r m; IFS= read -r p; IFS= read -r u; IFS= read -r ut; m=${m//$'\''\037'\''/$'\''\n'\''}; exec '"$(printf %q "$POCKET_NOTIFY_COMMAND")"' "$t" "$m" "$p" "$u" "$ut" html'
# the remote command is ssh's last argument, and it is one line: two pushes with different data give the same one
for n in 1 2; do
  ask $'echo hi\n' "constant $n" "constant-item-$n" >/dev/null
  check "the remote command is the same constant, push $n" "$(tail -1 "$T/ssh.argv")" "$want_remote"
done

# 3b: the newlines arrive when the notify host's login shell is bash, or zsh
for sh in bash zsh; do
  if [ "$sh" = zsh ] && ! command -v zsh >/dev/null 2>&1; then echo "skip: no zsh"; continue; fi
  rm -f "$T/notify.args"
  # shellcheck disable=SC2016 # the dollar sign is part of the data
  odd='back\slash %s $x * ?'
  STUB_SHELL=$sh askf "$odd" --does "$odd" >/dev/null
  check "under $sh: six arguments" "$(argc)" 6
  check "under $sh: the title as written" "$(arg 1)" "$odd"
  check "under $sh: the message has its newlines" "$(msg)" "<b>$odd</b>
$(footer test:asker flag-item)"
  check "under $sh: the sixth argument is html" "$(arg 6)" html
done

# 3c: the answer-shaped push: --label, --does and --mark
id=$(askf 'release tackroom 0.1.0' --label 321a --does 'Tags v0.1.0 (private).' --mark release)
check "flags: the id" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$id")" 1
check "flags: the title is mark, label and --does" "$(arg 1)" "🚀 321a → Tags v0.1.0 (private)."
check "flags: the bold line is the why, then the footer" "$(msg)" "<b>release tackroom 0.1.0</b>
$(footer test:asker flag-item)"
check "flags: no font colour anywhere" "$(arg 2 | grep -c -i -E 'font|color')" 0
# 5: the card and show lead with the same label, action and bold line
check "the card: the title's line, then the why, two lines" "$(SSH_ORIGINAL_COMMAND="card $id" SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door)" "🚀 321a → Tags v0.1.0 (private).
release tackroom 0.1.0"
check "show, after its id and hash line" "$("$pocket" show "$id" | sed 1d)" "🚀 321a → release tackroom 0.1.0
Tags v0.1.0 (private).
from test:asker on flag-item

echo f"
id=$(askf 'plain why')
check "the card with no flags: the action, then the waiting line" "$(SSH_ORIGINAL_COMMAND="card $id" SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door)" "plain why
Waiting: Go runs it · Skip drops it"
check "show with no flags" "$("$pocket" show "$id" | sed 1d)" "plain why
from test:asker on flag-item

echo f"
askf 'pay the invoice' --mark spend >/dev/null
check "spend, no label: the mark, then the why" "$(arg 1)" "💸 pay the invoice"
askf 'restart the thing' --label 12-b >/dev/null
check "a label, no mark" "$(arg 1)" "12-b → restart the thing"
# a long why is cut for the title only, at a word boundary, never through a character
long="$(printf 'seven77 %.0s' {1..9})last-words-that-do-not-fit and-more"      # 72 characters, then a 26-character word
id=$(askf "$long" --label 1a)
check "a long why: the title is cut at a word boundary" "$(arg 1)" "1a → $(printf 'seven77 %.0s' {1..8})seven77…"
check "a long why: the card has it whole" "$("$pocket" show "$id" | sed -n 2p)" "1a → $long"
accents=$(printf '\303\251-%.0s' {1..60})                                       # 120 characters, no space
askf "$accents" >/dev/null
check "no word boundary: cut after 80 characters, none split" "$(arg 1)" "$(printf '\303\251-%.0s' {1..40})…"
eighty="$(printf 'abc %.0s' {1..19})wxyz"                                        # exactly 80
askf "$eighty" >/dev/null
check "80 characters: not cut" "$(arg 1)" "$eighty"
sha=0123456789012345678901234567890123456789
askf "tip TIP=$sha" --does "at TIP=$sha" >/dev/null
check "a TIP=<hash> is no secret, in the why or --does" "$(arg 1) / $(arg 2 | head -1)" "at TIP=$sha / <b>tip TIP=$sha</b>"
# 3d: a flag that breaks its limits: one line naming it, exit 2, nothing queued or sent
before=$(queued); rm -f "$T/notify.args"
bad() {  # name flag value
  local out rc; out=$(askf plain "$2" "$3" 2>&1); rc=$?
  check "$1: exit 2, one line naming $2" "$rc $(wc -l <<<"$out" | tr -d ' ') $(grep -c -e "$2" <<<"$out")" "2 1 1"
}
bad "a 13-character label" --label abcdefghijklm
bad "a label with a space" --label '3 a'
bad "a label with an underscore" --label 3_a
bad "an empty label" --label ''
bad "a 201-byte --does" --does "$(printf 'ab %.0s' {1..67})"
bad "a two-line --does" --does $'one\ntwo'
bad "a --does with an escape byte" --does $'a\033b'
bad "an empty --does" --does ''
bad "another mark" --mark deploy
bad "an empty mark" --mark ''
check "nothing was queued" "$(queued)" "$before"
check "and nothing was sent" "$([ -e "$T/notify.args" ] && echo sent || echo quiet)" quiet
check "a 12-character label and a 200-byte --does are taken" "$(askf plain --label abcdefghij-1 --does "$(printf 'ab %.0s' {1..66})ab" | grep -c -E '^[0-9a-f]{8}$')" 1

# 4: a failed send never loses the entry
id=$(ask $'echo keep-me\n' "should survive" 2>"$T/err" ; true)
STUB_FAIL=1 ask $'echo keep-me\n' "should survive" > "$T/out" 2> "$T/err"; rc=$?
check "failed send: ask exits 0" "$rc" 0
fid=$(cat "$T/out")
check "failed send: the id is printed" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$fid")" 1
check "failed send: a warning says so" "$(grep -c 'is queued, but the notification was not sent' "$T/err")" 1
check "failed send: the warning names the ssh error" "$(grep -c 'Connection refused' "$T/err")" 1
check "failed send: the entry exists" "$("$pocket" show "$fid" | tail -1)" "echo keep-me"
check "failed send: the entry is pending" "$(cat "$T/state/run/$fid.status")" pending
# a send that hangs is abandoned
start=$SECONDS
STUB_SLEEP=30 POCKET_NOTIFY_LIMIT=1 ask $'echo slow\n' "slow ssh" > "$T/out" 2> "$T/err"; rc=$?
check "a hung send: ask returns" "$(( SECONDS - start < 10 ))" 1
check "a hung send: exit 0" "$rc" 0
check "a hung send: warned" "$(grep -c 'not sent' "$T/err")" 1
check "a hung send: the entry exists" "$("$pocket" show "$(cat "$T/out")" | tail -1)" "echo slow"
check "a hung send leaves nothing running" "$(pgrep -f "$T/bin/ssh" | wc -l | tr -d ' ')" 0
# off switch, and no temp file left behind
rm -f "$T/notify.args"
POCKET_NOTIFY=none ask $'echo q\n' "quiet" >/dev/null
check "POCKET_NOTIFY=none sends nothing" "$([ -e "$T/notify.args" ] && echo sent || echo quiet)" quiet
check "no temp files are left in the queue" "$(ls "$T/state/run" | grep -c '^tmp\.')" 0

# 6: each entry records the push outcome, and `pocket result` shows it
stub() { printf '%s\n' "$1" > "$H/stub.rc"; if [ -n "${2:-}" ]; then printf '%s\n' "$2" > "$H/stub.err"; else rm -f "$H/stub.err"; fi; }
stub 1 "notify: login failed"
id=$(ask $'echo p1\n' "push fails" 2>"$T/err")
check "a failed push: result says NOT sent, with the exit and the first stderr line" "$(grep '^push:' <("$pocket" result "$id"))" "push: NOT sent (exit 1: notify: login failed)"
check "a failed push: the stderr line is unchanged" "$(grep -c "pocket: entry $id is queued, but the notification was not sent (exit 1): " "$T/err")" 1
notice_prefix=$(printf 'note %.0s' {1..39}; printf 'fin ')
stub 1 "${notice_prefix}"$'\xc3\xa9'
id=$(ask $'echo p1utf8\n' "push text" 2>"$T/err")
check "a clipped warning ends on a character boundary" \
  "$(LC_ALL=C grep -a -x -c -F "pocket: entry $id is queued, but the notification was not sent (exit 1): $notice_prefix" "$T/err")" 1
check "a clipped push record ends on a character boundary" \
  "$(cmp -s <(printf 'push: NOT sent (exit 1: %s)\n' "$notice_prefix") "$T/state/run/$id.push" && echo exact)" exact
stub 1 $'x\xc2\x9by\xe2\x80\xaez\xe2\x09\x80\xae'
id=$(ask $'echo p1clean\n' "push marks" 2>"$T/err")
check "the warning holds no control or direction mark" \
  "$(LC_ALL=C grep -a -x -c -F "pocket: entry $id is queued, but the notification was not sent (exit 1): xyz" "$T/err")" 1
check "nor does the push record" "$(cmp -s <(printf 'push: NOT sent (exit 1: xyz)\n') "$T/state/run/$id.push" && echo exact)" exact
stub 1 $'\xe2\x09\x80\xae'
id=$(ask $'echo p1empty\n' "push only marks" 2>"$T/err")
check "a message that is only a mark leaves the record with none" "$(cmp -s <(printf 'push: NOT sent (exit 1)\n') "$T/state/run/$id.push" && echo exact)" exact
# a command that prints several lines, the cause last: the stored line must name the cause
stub 1 "$(printf 'notify: reading keys\nnotify: login said: token expired\nnotify: login failed')"
id=$(ask $'echo p1b\n' "push fails after the path line" 2>"$T/err")
check "a real failure: result names the cause, the last line" "$(grep '^push:' <("$pocket" result "$id"))" "push: NOT sent (exit 1: notify: login failed)"
stub 1 "$(printf 'notify: reading keys\nlogin: logged in\nnotify: server returned HTTP 400')"
id=$(ask $'echo p1c\n' "push refused with an http error" 2>"$T/err")
check "a refused push: result names the HTTP error, not the login line" "$(grep '^push:' <("$pocket" result "$id"))" "push: NOT sent (exit 1: notify: server returned HTTP 400)"
stub 0 "notify: reading keys"
id=$(ask $'echo p2\n' "push sent" 2>"$T/err")
check "a sent push: result says sent" "$(grep '^push:' <("$pocket" result "$id"))" "push: sent"
check "a sent push prints no warning but the --does hint" "$(err_lines | grep -v -c 'no --does')" 0
stub 0
id=$(ask $'echo p4\n' "push no path line" 2>"$T/err")
check "a push with no stderr: result says sent" "$(grep '^push:' <("$pocket" result "$id"))" "push: sent"
stub 1 "notify: x $(printf 'A%.0s' $(seq 45)) y"
id=$(ask $'echo p5\n' "push secret in err" 2>"$T/err")
check "the stored stderr line is redacted" "$("$pocket" result "$id" | grep -c -E 'A{40}')" 0
check "the stored stderr line says so" "$("$pocket" result "$id" | grep -c 'redacted')" 1
stub 0
id=$(POCKET_NOTIFY=none ask $'echo p6\n' "notify off")
check "with POCKET_NOTIFY=none the entry has no push line" "$("$pocket" result "$id" | grep -c '^push:')" 0

# 7: notify=pushover: the card goes through pocket push, on the notify host over ssh when one is set, else here
UKEY=FAKEuserkey-canary-4c1d AKEY=FAKEapptoken-canary-9e2b
mkdir -p "$T/keys" "$H/.local/bin"
printf '%s\n' "$UKEY" > "$T/keys/user"; printf '%s\n' "$AKEY" > "$T/keys/app"
# shellcheck disable=SC2016 # the dollar sign is for the file written
printf '#!/usr/bin/env bash\ncat "$1"\n' > "$T/bin/keycmd"
cat > "$T/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$CURL_ARGV"
cat > "$CURL_STDIN"
printf '\n%s' "${STUB_CODE:-200}"
STUB
chmod +x "$T/bin/keycmd" "$T/bin/curl"
# the pocket installed on the notify host: records that it ran, then runs this checkout's
# shellcheck disable=SC2016 # the dollar signs are for the file written
printf '#!/usr/bin/env bash\nprintf "%%s\\0" "$@" > "$NOTIFY_RECORD.push"\nexec %q "$@"\n' "$pocket" > "$H/.local/bin/pocket"
chmod +x "$H/.local/bin/pocket"
export CURL_ARGV=$T/curl.argv CURL_STDIN=$T/curl.stdin
# po [NAME=value ...] <why> [flags...]: an ask with notify=pushover
po() {
  local -a vars=()
  while [[ $1 == *=* ]]; do vars+=("$1"); shift; done
  local why=$1; shift
  rm -f "$CURL_ARGV" "$CURL_STDIN" "$SSH_ARGV" "$SSH_STDIN" "$NOTIFY_RECORD.push" "$T/notify.args"
  printf 'echo f\n' | env POCKET_NOTIFY=pushover POCKET_PUSH_USER_KEY_COMMAND="$T/bin/keycmd $T/keys/user" \
    POCKET_PUSH_APP_TOKEN_COMMAND="$T/bin/keycmd $T/keys/app" PATH="$T/bin:$PATH" ${vars[@]+"${vars[@]}"} \
    "$pocket" ask --item push-item --who test:asker --why "$why" "$@" 2>"$T/err" | tee -a "$T/po.out"
  cat "$T/err" >> "$T/po.out"
}
field() { sed -n "s/^form-string = \"$1=\\(.*\\)\"\$/\\1/p" "$CURL_STDIN"; }
sent_card() {  # where
  check "$1: the title, led by --does" "$(field title)" "3a → it & more"
  check "$1: the message, in the card's layout" "$(field message | sed -E 's/ · [0-9]{2}:[0-9]{2}$/ · TIME/')" '<b>pay &lt;it&gt;</b>\nGo runs it · Skip drops it\ntest:asker · push-item · TIME'
  check "$1: the link, priority and html" "$(field url) $(field url_title) $(field priority) $(field html)" "shortcuts://run-shortcut?name=Test%20Door&input=text&text=$id Open in Test Door 0 1"
  check "$1: the entry's push line" "$("$pocket" result "$id" | grep '^push:')" "push: sent"
  check "$1: no warning" "$(err_lines | wc -c | tr -d ' ')" 0
  check "$1: both keys reached curl's standard input" "$(field user) $(field token)" "$UKEY $AKEY"
  check "$1: no key in curl's arguments" "$(grep -c -F -e "$UKEY" -e "$AKEY" "$CURL_ARGV")" 0
}
id=$(po 'pay <it>' --label 3a --does 'it & more')
sent_card "over ssh"
check "over ssh: pocket push ran on the notify host" "$(tr '\0' '\n' < "$NOTIFY_RECORD.push" | head -1)" push
check "over ssh: no key crossed the link" "$(cat "$SSH_ARGV" "$SSH_STDIN" | grep -c -F -e "$UKEY" -e "$AKEY")" 0
check "over ssh: the notify command was not run" "$([ -e "$T/notify.args" ] && echo ran || echo quiet)" quiet
id=$(po POCKET_NOTIFY_HOST= 'pay <it>' --label 3a --does 'it & more')
sent_card "no notify host"
check "no notify host: no ssh" "$([ -e "$SSH_ARGV" ] && echo ssh || echo none)" none
for host in notify-host ''; do
  where=${host:-local}
  id=$(po "POCKET_NOTIFY_HOST=$host" STUB_CODE=400 'refused push'); rc=$?
  check "$where, HTTP 400: ask exits 0 and the entry waits" "$rc $(cat "$T/state/run/$id.status")" "0 pending"
  check "$where, HTTP 400: result names it" "$("$pocket" result "$id" | grep '^push:')" "push: NOT sent (exit 1: pocket: push: Pushover returned HTTP 400)"
  id=$(po "POCKET_NOTIFY_HOST=$host" "POCKET_PUSH_APP_TOKEN_COMMAND=$T/bin/nothing" 'bad key command')
  check "$where, bad key command: queued, no request, one line naming the setting" \
    "$(cat "$T/state/run/$id.status") $([ -e "$CURL_ARGV" ] && echo sent || echo quiet) $(err_lines | grep -v -c 'no --does') $(grep -c push_app_token_command "$T/err")" "pending quiet 1 1"
  id=$(po "POCKET_NOTIFY_HOST=$host" POCKET_PUSH_BACKEND=none 'backend none')
  check "$where, push_backend=none: not recorded as sent" "$("$pocket" result "$id" | grep '^push:')" "push: NOT sent (push_backend=none)"
done
id=$(po 'tip' --does "at TIP=$sha")
check "pushover: a bold TIP=<hash> is sent" "$("$pocket" result "$id" | grep '^push:')" "push: sent"

# 8: a reader that closes the ask's output after the first line (2>&1 | head -1) must not cost the push or its record.
# A 71-character --does prints a hint after the id, and that write meets the closed pipe. The reader keeps the first line
# (the id); the ask runs to its end inside the command substitution before the result is read.
LONG_DOES='Start the nightly build of the docs site and then publish it to staging'   # 71 characters
# head -1, but for bash's own stray line, which is no line of the ask's; grep -m 1 stops reading at its line, as head does
first_line() { grep -a -m 1 -v -E -e "$STRAY"; }
early() {  # [NAME=value ...]: an ask whose reader closes early; prints the id the reader got, its exit status goes to early.rc
  local -a vars=()
  while [[ ${1-} == *=* ]]; do vars+=("$1"); shift; done
  rm -f "$T/early.rc"
  { printf 'echo e\n' | env ${vars[@]+"${vars[@]}"} "$pocket" ask --item early-item --who test:asker --why "closed early" \
      --does "$LONG_DOES" 2>&1; echo $? > "$T/early.rc"; } | first_line
}
# exact <id> <line>: yes when the entry's push record is that line and a newline, byte for byte. bash 3.2 keeps what it
# could not write to the closed pipe and writes it with its next output, so a grep for the line is not enough.
exact() {
  if cmp -s <(printf '%s\n' "$2") "$T/state/run/$1.push"; then echo exact; else echo "got:"; cat "$T/state/run/$1.push"; fi
}
check "the early reader passes over bash's stray line" \
  "$(printf '%s\n' "$pocket: child setpgid (79085 to 79085): Operation not permitted" 0a1b2c3d | first_line)" 0a1b2c3d
check "the early reader keeps any other first line" "$(printf '%s\n' 'pocket: a warning' 0a1b2c3d | first_line)" "pocket: a warning"
stub 0
for n in 1 2 3; do
  id=$(early POCKET_NOTIFY=command)
  check "closed early, sent ($n): the record is the outcome line alone" "$(exact "$id" "push: sent")" exact
  check "closed early, sent ($n): the id came first and the ask ended 0" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$id") $(cat "$T/early.rc")" "1 0"
  check "closed early, sent ($n): the push holds none of the ask's own lines" "$(grep -a -c 'pocket: ' "$T/notify.args")" 0
  check "closed early, sent ($n): result says sent" "$("$pocket" result "$id" | grep '^push:')" "push: sent"
done
stub 1 "notify: login failed"
for n in 1 2 3; do
  id=$(early POCKET_NOTIFY=command)
  check "closed early, send fails ($n): the record is the outcome line alone" "$(exact "$id" "push: NOT sent (exit 1: notify: login failed)")" exact
  check "closed early, send fails ($n): the push holds none of the ask's own lines" "$(grep -a -c 'pocket: ' "$T/notify.args")" 0
  check "closed early, send fails ($n): result says NOT sent, with the cause" "$("$pocket" result "$id" | grep '^push:')" "push: NOT sent (exit 1: notify: login failed)"
done
stub 0
for n in 1 2 3; do
  id=$(early POCKET_NOTIFY=pushover POCKET_PUSH_BACKEND=none POCKET_NOTIFY_HOST= PATH="$T/bin:$PATH")
  check "closed early, push_backend=none ($n): the record is the outcome line alone" "$(exact "$id" "push: NOT sent (push_backend=none)")" exact
  check "closed early, push_backend=none ($n): result says NOT sent" "$("$pocket" result "$id" | grep '^push:')" "push: NOT sent (push_backend=none)"
done
id=$(early POCKET_NOTIFY=none)
check "closed early, POCKET_NOTIFY=none: no push line, as before" "$("$pocket" result "$id" | grep -c '^push:')" 0
# a reader that stays still gets the hint on stderr, and the same "was not sent" line
stub 1 "notify: login failed"
id=$(printf 'echo e\n' | POCKET_NOTIFY="command" "$pocket" ask --item early-item --who test:asker --why "stays" --does "$LONG_DOES" 2>"$T/err")
check "a reader that stays: the hint and the not-sent line are on stderr" "$(grep -c -e "card's first line" -e 'notification was not sent' "$T/err")" 2
stub 0

# 5: no push service key value on this computer
check "the script reads no Keychain" "$(grep -c -i -E 'find-generic-password|PO_TOKEN' "$src")" 0
check "no planted key in the script, the state directory or the output" "$(grep -r -a -F -e "$UKEY" -e "$AKEY" -- "$src" "$T/state" "$T/po.out" | wc -l | tr -d ' ')" 0
check "no key-shaped text in a stored push line (a service's name alone is fine: a notify command may say it on a failed send)" "$(cat "$T"/state/run/*.push | grep -c -i -E 'app-token|user-key|token=')" 0
# the phone's door has no way to ask or notify
check "ask over the phone key is refused" "$(SSH_ORIGINAL_COMMAND='ask --item x --who y --why z' "$pocket" --door >/dev/null 2>&1; echo $?)" 2

# a run stopped at the limit sends one push: the entry's title and the line, with no link
tap() { SSH_ORIGINAL_COMMAND=$1 SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door; }
hashof() { "$pocket" show "$1" | head -1 | cut -d' ' -f2; }
id=$(askf 'prune the branches' --label 7a); h=$(hashof "$id"); rm -f "$T/notify.args"
tap "run $id $h" >/dev/null 2>&1
check "a finished run sends nothing" "$([ -e "$T/notify.args" ] && echo sent || echo quiet)" quiet
id=$(printf 'sleep 5\n' | "$pocket" ask --item stop-item --who test:asker --why 'prune the branches' --label 7a); h=$(hashof "$id")
rm -f "$T/notify.args"
out=$(PHONE_RUN_LIMIT=1 POCKET_KILL_GRACE=1 tap "run $id $h" 2>/dev/null)
check "a stopped run: the push's title is the entry's" "$(arg 1)" "7a → prune the branches"
check "a stopped run: the push says the line" "$(arg 2)" "stopped at the run limit (1 s), not finished: run it from a terminal"
check "a stopped run: the push has no link" "$(argc) $(arg 4)$(arg 5)" "6 "
check "a stopped run: the report still has its status" "$(grep -c -x 'status failed' <<<"$out")" 1
check "a stopped run: result keeps the ask's own push record" "$("$pocket" result "$id" | grep -c -x 'push: sent')" 1
id=$(printf 'sleep 5\n' | "$pocket" ask --item stop-item --who test:asker --why quiet); h=$(hashof "$id"); rm -f "$T/notify.args"
PHONE_RUN_LIMIT=1 POCKET_KILL_GRACE=1 POCKET_NOTIFY=none tap "run $id $h" >/dev/null 2>&1
check "notify=none: a stopped run sends nothing" "$([ -e "$T/notify.args" ] && echo sent || echo quiet)" quiet
id=$(printf 'sleep 5\n' | "$pocket" ask --item stop-item --who test:asker --why lost); h=$(hashof "$id")
out=$(STUB_FAIL=1 PHONE_RUN_LIMIT=1 POCKET_KILL_GRACE=1 tap "run $id $h" 2>"$T/err")
check "a stop push that fails: the report is whole" "$(grep -c -x 'status failed' <<<"$out")" 1
check "a stop push that fails: one line says so" "$(grep -c 'was stopped, but the notification was not sent' "$T/err")" 1
id=$(printf 'sleep 5\n' | "$pocket" ask --item stop-item --who test:asker --why marked); h=$(hashof "$id")
stub 1 $'x\xc2\x9by\xe2\x80\xaez'
PHONE_RUN_LIMIT=1 POCKET_KILL_GRACE=1 tap "run $id $h" >/dev/null 2>"$T/err"
check "a stop push that fails: its line holds no control or direction mark" \
  "$(LC_ALL=C grep -a -x -c -F "pocket: $id was stopped, but the notification was not sent (exit 1): xyz" "$T/err")" 1
stub 0
# a why that mentions a shortcuts link still reaches the phone: pocket push refuses that text in html, so it is broken up
rm -f "$T/notify.args"
printf 'echo s\n' | "$pocket" ask --item stop-item --who test:asker --why 'fix ShortCuts://x' --does 'a thing' >/dev/null 2>&1
check "the ask's push breaks up shortcuts: in the why" "$(arg 2 | head -n 1)" "<b>fix ShortCuts ://x</b>"
# a why edited on disk to hold a hidden character never reaches the stopped run's push
id=$(printf 'sleep 5\n' | "$pocket" ask --item stop-item --who test:asker --why plain); h=$(hashof "$id"); rm -f "$T/notify.args"
chmod 600 "$T/state/run/$id.meta"; { grep -v '^why ' "$T/state/run/$id.meta"; printf 'why FORGE\xe2\x80\xa8why\n'; } > "$T/meta"; cat "$T/meta" > "$T/state/run/$id.meta"
PHONE_RUN_LIMIT=1 POCKET_KILL_GRACE=1 tap "run $id $h" >/dev/null 2>&1
check "a stopped run's push hides a stored why" "$(arg 1)" "(hidden characters removed)"
rm -f "$T/notify.args"
printf 'echo s\n' | "$pocket" ask --item stop-item --who t:shortcuts:a --why y --does d >/dev/null 2>&1
check "the ask's push breaks up shortcuts: in the session name" "$(arg 2 | grep -c 'shortcuts:')$(arg 2 | grep -c 't:shortcuts :a')" 01
exit $fail
