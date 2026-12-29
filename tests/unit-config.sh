#!/usr/bin/env bash
# Tests for lib/config.sh: defaults, precedence, aliases, the file rules and each key's check.
# Run with: bash tests/unit-config.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
real_lib=$here/../lib/config.sh
T=$(mktemp -d); trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
H=$T/home; mkdir -p "$H/.config/pocket"
CFG=$H/.config/pocket/config
DENY=$H/.config/pocket/deny
uid=$(id -u)
# the tests load a temporary copy whose account home is the scratch home; the real lookup is tried on its own below
lib=$T/config.sh; cp "$real_lib" "$lib" 2>/dev/null; printf '_pocket_account_home() { printf %%s "%s"; }\n' "$H" >> "$lib"
[ -r "$real_lib" ] || { echo "FAIL lib/config.sh is not there"; exit 1; }

# load [NAME=value ...] -- <key>: loads in a clean environment and prints cfg_<key>; stderr goes to $T/err
load() {
  local -a vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  env -i HOME="$H" PATH="$PATH" ${vars[@]+"${vars[@]}"} bash -c '
    set -u; . "$1"; pocket_config_load || exit $?
    if [ "$2" = deny ]; then for d in ${cfg_deny[@]+"${cfg_deny[@]}"}; do printf "%s|" "$d"; done
    else v=cfg_$2; printf "%s" "${!v}"; fi' _ "$lib" "$2" 2>"$T/err"
}
rc() { load "$@" >/dev/null; echo $?; }
conf() { printf "$@" > "$CFG"; chmod 600 "$CFG"; }
noconf() { rm -f "$CFG" "$DENY"; }
says() { grep -c -F -e "$1" "$T/err"; }
# refused <name> <text in the reason> [NAME=value ...]
refused() { local name=$1 want=$2; shift 2; check "$name: exit 2" "$(rc "$@" -- state_dir)" 2; check "$name: says why" "$(says "$want")" 1; }

# 1: defaults with no file
noconf
check "default state_dir" "$(load -- state_dir)" "$H/.local/state/pocket"
check "default run_limit" "$(load -- run_limit)" 120
check "default kill_grace" "$(load -- kill_grace)" 5
check "default notify" "$(load -- notify)" none
check "default notify_host" "$(load -- notify_host)" ""
check "default notify_command" "$(load -- notify_command)" ""
check "default scratch_prefixes uses this uid" "$(load -- scratch_prefixes)" "/private/tmp/claude-$uid/ /tmp/claude-$uid/"
check "default shortcut_name" "$(load -- shortcut_name)" Pocket
check "default read_before_go" "$(load -- read_before_go)" off
check "send_address has no default" "$(rc -- send_address):$(load -- send_address)" "0:"
check "default attach_command" "$(load -- attach_command)" "tmux attach -t"
check "default attach_app" "$(load -- attach_app)" com.apple.Terminal
check "default push_backend" "$(load -- push_backend)" pushover
check "default push_user_key_command" "$(load -- push_user_key_command)" ""
check "default push_app_token_command" "$(load -- push_app_token_command)" ""
check "default tell_command" "$(load -- tell_command)" ""
check "default tell_names" "$(load -- tell_names)" ""
check "no deny file adds nothing" "$(load -- deny)" ""
check "a missing file under POCKET_CONFIG is all defaults" "$(load POCKET_CONFIG="$T/none" -- run_limit)" 120

# 2: the file beats the default, for every key
conf 'send_address=desk.example.test\n'
check "send_address from the file" "$(load -- send_address)" desk.example.test
check "empty environment keeps the address" "$(load POCKET_SEND_ADDRESS= -- send_address)" desk.example.test
check "POCKET_SEND_ADDRESS beats the file" "$(load POCKET_SEND_ADDRESS=::1 -- send_address)" ::1
conf 'send_address=0.0.0.0\n'
check "address checks apply only to --send" "$(rc -- send_address):$(load -- send_address)" "0:0.0.0.0"
conf 'state_dir=/s\nrun_limit=7\nkill_grace=2\nnotify=command\nnotify_host=h1\nnotify_command=/opt/n.sh\nscratch_prefixes=/tmp/a/ /private/tmp/b/c/\nshortcut_name=My Door_2-x\n'
for pair in state_dir=/s run_limit=7 kill_grace=2 notify=command notify_host=h1 notify_command=/opt/n.sh "scratch_prefixes=/tmp/a/ /private/tmp/b/c/" "shortcut_name=My Door_2-x"; do
  check "file sets ${pair%%=*}" "$(load -- "${pair%%=*}")" "${pair#*=}"
done
check "POCKET_CONFIG names another file" "$(printf 'run_limit=9\n' > "$T/other"; chmod 600 "$T/other"; load POCKET_CONFIG="$T/other" -- run_limit)" 9

# 3: environment beats the file; POCKET_ beats PHONE_; empty is unset
for pair in STATE_DIR=/e RUN_LIMIT=11 KILL_GRACE=3 NOTIFY=none NOTIFY_HOST=h2 NOTIFY_COMMAND=/e.sh SCRATCH_PREFIXES=/tmp/z/ SHORTCUT_NAME=Other; do
  name=${pair%%=*}; key=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
  check "POCKET_$name beats the file" "$(load "POCKET_$pair" -- "$key")" "${pair#*=}"
done
check "PHONE_STATE_DIR beats the file" "$(load PHONE_STATE_DIR=/p -- state_dir)" /p
check "PHONE_RUN_LIMIT is read" "$(load PHONE_RUN_LIMIT=13 -- run_limit)" 13
check "PHONE_KILL_GRACE is read" "$(load PHONE_KILL_GRACE=4 -- kill_grace)" 4
check "PHONE_NOTIFY_HOST is read" "$(load PHONE_NOTIFY_HOST=h3 -- notify_host)" h3
check "PHONE_NOTIFY=off means none" "$(load PHONE_NOTIFY=off -- notify)" none
check "PHONE_NOTIFY=on means command" "$(conf 'notify_host=h\nnotify_command=/n\n'; load PHONE_NOTIFY=on -- notify)" command
check "PHONE_NOTIFY any other value means command" "$(load PHONE_NOTIFY=1 -- notify)" command
conf 'run_limit=7\n'
check "POCKET_STATE_DIR beats PHONE_STATE_DIR" "$(load PHONE_STATE_DIR=/p POCKET_STATE_DIR=/q -- state_dir)" /q
check "POCKET_RUN_LIMIT beats PHONE_RUN_LIMIT" "$(load PHONE_RUN_LIMIT=13 POCKET_RUN_LIMIT=14 -- run_limit)" 14
check "POCKET_KILL_GRACE beats PHONE_KILL_GRACE" "$(load PHONE_KILL_GRACE=4 POCKET_KILL_GRACE=6 -- kill_grace)" 6
check "POCKET_NOTIFY_HOST beats PHONE_NOTIFY_HOST" "$(load PHONE_NOTIFY_HOST=h3 POCKET_NOTIFY_HOST=h4 -- notify_host)" h4
check "POCKET_NOTIFY beats PHONE_NOTIFY" "$(load PHONE_NOTIFY=on POCKET_NOTIFY=none -- notify)" none
check "an empty POCKET_ value is unset" "$(load POCKET_RUN_LIMIT= -- run_limit)" 7
check "an empty PHONE_ value is unset" "$(load PHONE_RUN_LIMIT= -- run_limit)" 7
check "an empty POCKET_ value does not hide the PHONE_ one" "$(load PHONE_RUN_LIMIT=13 POCKET_RUN_LIMIT= -- run_limit)" 13

conf 'attach_command=connect --session\nattach_app=org.example.Terminal\n'
check "file sets attach command" "$(load -- attach_command)" 'connect --session'
check "file sets attach app" "$(load -- attach_app)" org.example.Terminal
check "env overrides attach command" "$(load 'POCKET_ATTACH_COMMAND=other --attach' -- attach_command)" 'other --attach'
check "env overrides attach app" "$(load POCKET_ATTACH_APP=com.example.Other -- attach_app)" com.example.Other
for key in attach_command attach_app; do
  conf "$key=\n"; refused "empty $key" "$key must be nonempty"
  noconf; refused "blank $key" "$key must not be blank" "POCKET_$(printf %s "$key" | tr '[:lower:]' '[:upper:]')=   "
  noconf; refused "control in $key" "$key must be nonempty" "POCKET_$(printf %s "$key" | tr '[:lower:]' '[:upper:]')="$'bad\nvalue'
done
noconf; refused "invalid app identifier" 'attach_app must be an app bundle identifier' 'POCKET_ATTACH_APP=My Terminal'

# 4: file rules
conf '# a comment\n\n   \n  # indented comment\n  run_limit  =  8\nshortcut_name = Door\r\nkill_grace=2'
check "comments, blank lines and spaces around =" "$(load -- run_limit)" 8
check "a trailing CR is stripped" "$(load -- shortcut_name)" Door
check "a last line with no newline is read" "$(load -- kill_grace)" 2
conf 'state_dir=/a "b" c=d # e\n'
check "no quoting: the value runs to end of line" "$(load -- state_dir)" '/a "b" c=d # e'
# an unknown key (a newer pocket's setting) warns once and is skipped; the known keys around it still load
conf 'run_limit=8\nbogus=1\nkill_grace=3\n'
check "an unknown key: exit 0" "$(rc -- run_limit)" 0
check "an unknown key: the warning names its line and key" "$(grep -c -x -F "pocket: config line 2: unknown key 'bogus', ignored (a newer pocket's setting?)" "$T/err")" 1
check "an unknown key: the warning is the only stderr line" "$(wc -l < "$T/err" | tr -d ' ')" 1
check "an unknown key: the key before it loads" "$(load -- run_limit)" 8
check "an unknown key: the key after it loads" "$(load -- kill_grace)" 3
conf 'bogus=1\nrun_limit=8\nbogus=2\n'
check "an unknown key twice: one warning" "$(rc -- run_limit):$(grep -c "unknown key 'bogus'" "$T/err")" "0:1"
conf 'bo\001gus=1\n'
check "an unknown key: control characters are stripped from the warning" "$(rc -- run_limit):$(grep -c -F "unknown key 'bogus', ignored" "$T/err")" "0:1"
conf 'run_limit=abc\nbogus=1\n'
refused "a bad value beside an unknown key" "run_limit must be a positive whole number, not 'abc'"
check "a bad value beside an unknown key: says bad config" "$(says "pocket: bad config:")" 1
conf '# c\nrun_limit=8\n\nrun_limit=9\n'
refused "a repeated key" "line 4: repeated key 'run_limit'"
conf 'run_limit\n'
refused "a line with no =" "line 1: not a key=value line"
conf 'run_limit state_dir=1\n'
refused "two words before =" "line 1: unknown key"
conf '=x\n'
refused "an empty key" "line 1: unknown key ''"
conf 'ru\tn=1\n'
refused "a key holding a tab" "line 1: unknown key"
check "a key holding a tab: no warning, a refusal" "$(rc -- state_dir):$(says "ignored")" "2:0"
noconf; mkdir "$CFG"
refused "a config that is a folder" "unreadable or not a file"
rmdir "$CFG"; ln -s "$T/nowhere" "$CFG"
refused "a dangling link" "unreadable or not a file"
noconf
if [ "$uid" = 0 ]; then
  echo "skip unreadable and not-owned checks: running as root"
else
  conf 'run_limit=8\n'; chmod 000 "$CFG"
  refused "an unreadable config" "unreadable"
  noconf; mkdir "$T/closed"; chmod 000 "$T/closed"
  refused "a config in a folder that cannot be searched" "unreadable" POCKET_CONFIG="$T/closed/config"
  refused "a deny file in a folder that cannot be searched" "unreadable" POCKET_DENY="$T/closed/deny"
  chmod 700 "$T/closed"
  refused "a config another user owns" "not owned by you" POCKET_CONFIG=/etc/hosts
  refused "a deny file another user owns" "not owned by you" POCKET_DENY=/etc/hosts
fi

# 5: ownership and mode, config and deny
for m in 620 602 666; do
  conf 'run_limit=8\n'; chmod "$m" "$CFG"
  refused "a config with mode $m" "writable by group or others"
  noconf; printf 'curl:*\n' > "$DENY"; chmod "$m" "$DENY"
  refused "a deny file with mode $m" "writable by group or others"
done
noconf; conf 'run_limit=8\n'; chmod 644 "$CFG"
check "a config others may only read is fine" "$(load -- run_limit)" 8
noconf; printf 'run_limit=6\n' > "$T/real"; chmod 600 "$T/real"; ln -s "$T/real" "$CFG"
check "a link to a good file is read" "$(load -- run_limit)" 6
chmod 666 "$T/real"
refused "a link to a file others may write" "writable by group or others"

# 6: each key's check
noconf
for k in run_limit kill_grace; do
  K=$(printf '%s' "$k" | tr '[:lower:]' '[:upper:]')
  for v in 0 -1 1.5 abc 007 '1 2' 'x[$(id)]'; do refused "$k='$v'" "$k must be a positive whole number" "POCKET_$K=$v"; done
  conf '%s=\n' "$k"; refused "$k empty in the file" "$k must be a positive whole number"; noconf
done
refused "an unknown notify value" "notify must be none, command or pushover" POCKET_NOTIFY=off
refused "notify=command with no host" "notify=command needs notify_host" POCKET_NOTIFY=command POCKET_NOTIFY_COMMAND=/n
refused "notify=command with no command" "notify=command needs notify_command" POCKET_NOTIFY=command POCKET_NOTIFY_HOST=h
check "notify=command with both loads" "$(rc POCKET_NOTIFY=command POCKET_NOTIFY_HOST=h POCKET_NOTIFY_COMMAND=/n -- notify)" 0
for v in n.sh '~/n.sh' '$HOME/n.sh' './n'; do refused "notify_command='$v'" "notify_command must be an absolute path" "POCKET_NOTIFY_COMMAND=$v"; done
# shellcheck disable=SC2016,SC2088 # the values are literal text for the check
for v in t.sh '~/t.sh' '$HOME/t.sh' './t'; do conf 'tell_command=%s\n' "$v"; refused "tell_command='$v'" "tell_command must be an absolute path"; done
check "tell_command from the file" "$(conf 'tell_command=/opt/t.sh\n'; load -- tell_command)" /opt/t.sh
# tell_names is an ordinary key: default, file, environment. Its pattern is checked by ask, never here: a typo must not stop every verb
check "tell_names from the file" "$(conf 'tell_names=mac:[a-z]+|planner\n'; load -- tell_names)" 'mac:[a-z]+|planner'
check "tell_names from the environment" "$(noconf; load POCKET_TELL_NAMES='mac:x' -- tell_names)" 'mac:x'
check "the environment beats the file" "$(conf 'tell_names=mac:y\n'; load POCKET_TELL_NAMES='mac:x' -- tell_names)" 'mac:x'
check "a pattern that is not valid does not stop the config" "$(conf 'tell_names=a)|(b\n'; load -- tell_names)" 'a)|(b'
check "POCKET_TELL_COMMAND does not set it" "$(noconf; load POCKET_TELL_COMMAND=/e/t -- tell_command)" ""
check "and does not beat the file" "$(conf 'tell_command=/opt/t.sh\n'; load POCKET_TELL_COMMAND=/e/t -- tell_command)" /opt/t.sh
printf 'tell_command=/other/t.sh\n' > "$T/other"; chmod 600 "$T/other"
check "a file POCKET_CONFIG names does not set it" "$(noconf; load POCKET_CONFIG="$T/other" -- tell_command)" ""
check "nor override the user's own file" "$(conf 'tell_command=/opt/t.sh\n'; load POCKET_CONFIG="$T/other" -- tell_command)" /opt/t.sh
# the real lookup: the account's home from the user database, not HOME
# shellcheck disable=SC2016 # the script text is for the inner bash
check "the real lookup finds the account's own home" "$(env -i PATH="$PATH" bash -c '. "$1"; _pocket_account_home' _ "$real_lib")" "$(eval "printf '%s' ~$(id -un)")"
# shellcheck disable=SC2016 # the script text is for the inner bash
check "HOME does not change it" "$(env -i HOME=/nonexistent PATH="$PATH" bash -c '. "$1"; _pocket_account_home' _ "$real_lib")" "$(eval "printf '%s' ~$(id -un)")"
home_tell_check() {  # check name, config library
  # shellcheck disable=SC2016 # the script text is for the inner bash
  check "$1" "$(env -i HOME="$H" PATH="$PATH" bash -c '
    set -u; . "$1"; pocket_config_load || exit 9
    printf "%s " "$cfg_run_limit"
    if [ "$cfg_tell_command" = /opt/home-only.sh ]; then printf read; else printf ignored; fi' _ "$2" 2>/dev/null)" '77 ignored'
}
conf 'run_limit=77\ntell_command=/opt/home-only.sh\n'
home_tell_check "a tell_command in the folder HOME names is not read" "$real_lib"
# Run the same check on a scratch account that has its own tell_command, even on a host without one.
account_home=$T/account-home
mkdir -p "$account_home/.config/pocket"
printf 'tell_command=/opt/account.sh\n' > "$account_home/.config/pocket/config"
chmod 600 "$account_home/.config/pocket/config"
account_lib=$T/account-config.sh
cp "$real_lib" "$account_lib"
printf '_pocket_account_home() { printf %%s "%s"; }\n' "$account_home" >> "$account_lib"
check "scratch account has its own tell_command" "$(lib=$account_lib load -- tell_command)" /opt/account.sh
home_tell_check "a tell_command under HOME is ignored when the account sets its own" "$account_lib"
# a program named id on PATH picks no other account
mkdir -p "$T/fakebin"; printf '#!/bin/sh\necho -\n' > "$T/fakebin/id"; chmod +x "$T/fakebin/id"
# shellcheck disable=SC2016 # a script's own text
check "a fake id on PATH changes nothing" "$(env -i HOME="$H" PATH="$T/fakebin:$PATH" bash -c '. "$1"; _pocket_account_home' _ "$real_lib")" "$(eval "printf '%s' ~$(/usr/bin/id -un)")"
noconf
for v in -oProxyCommand=x 'a b'; do refused "notify_host='$v'" "notify_host must be a host name" "POCKET_NOTIFY_HOST=$v"; done
for v in / /tmp/ /private/tmp/ /tmp/a /var/tmp/a/ tmp/a/ /tmp/../ /tmp/a/../ /tmp/./ /tmp// /private/tmp/../etc/ '/tmp/a/ /'; do
  refused "scratch_prefixes='$v'" "scratch_prefixes" "POCKET_SCRATCH_PREFIXES=$v"
done
conf 'scratch_prefixes=\n'
check "an empty scratch_prefixes in the file allows none" "$(rc -- scratch_prefixes):$(load -- scratch_prefixes)" "0:"
for v in 'a\b' 'a&b' 'a?b' 'a/b' 'a%20' 'a#' 'é'; do noconf; refused "shortcut_name='$v'" "shortcut_name may hold" "POCKET_SHORTCUT_NAME=$v"; done
conf 'shortcut_name=\n'; refused "an empty shortcut_name" "shortcut_name may hold"
for v in on off; do
  conf 'read_before_go=%s\n' "$v"
  check "read_before_go=$v in the file" "$(load -- read_before_go)" "$v"
  check "empty POCKET_READ_BEFORE_GO keeps $v" "$(load POCKET_READ_BEFORE_GO= -- read_before_go)" "$v"
  other=on; [ "$v" = on ] && other=off
  check "POCKET_READ_BEFORE_GO=$other overrides $v" "$(load "POCKET_READ_BEFORE_GO=$other" -- read_before_go)" "$other"
done
for v in '' ON yes 'on '; do
  conf 'read_before_go=%s\n' "$v"
  refused "read_before_go='$v' in the file" read_before_go
  noconf
  [ -z "$v" ] || refused "POCKET_READ_BEFORE_GO='$v'" read_before_go "POCKET_READ_BEFORE_GO=$v"
done
conf 'state_dir=\n'; refused "an empty state_dir" "state_dir is empty"

# 6b: pocket push's settings and notify=pushover
noconf; conf 'push_backend=none\npush_user_key_command=/opt/k get user\npush_app_token_command=/opt/k get app\n'
check "file sets push_backend" "$(load -- push_backend)" none
check "file sets push_user_key_command" "$(load -- push_user_key_command)" "/opt/k get user"
check "file sets push_app_token_command" "$(load -- push_app_token_command)" "/opt/k get app"
check "POCKET_PUSH_BACKEND beats the file" "$(load POCKET_PUSH_BACKEND=pushover -- push_backend)" pushover
check "POCKET_PUSH_USER_KEY_COMMAND beats the file" "$(load 'POCKET_PUSH_USER_KEY_COMMAND=/e u' -- push_user_key_command)" "/e u"
check "POCKET_PUSH_APP_TOKEN_COMMAND beats the file" "$(load 'POCKET_PUSH_APP_TOKEN_COMMAND=/e a' -- push_app_token_command)" "/e a"
noconf
check "notify=pushover needs no host or command" "$(rc POCKET_NOTIFY=pushover -- notify):$(load POCKET_NOTIFY=pushover -- notify)" 0:pushover
refused "an unknown push_backend" "push_backend must be pushover or none" POCKET_PUSH_BACKEND=ntfy
refused "a bad lob" "lob must be on or off, not 'maybe'" POCKET_LOB=maybe
check "lob is off by default" "$(load -- lob)" off
check "POCKET_LOB=on turns lob on" "$(load POCKET_LOB=on -- lob)" on
for k in push_user_key_command push_app_token_command; do
  K=$(printf '%s' "$k" | tr '[:lower:]' '[:upper:]')
  tilde='~'
  for v in tackroom "$tilde/k get" "\$HOME/k" './k' ' /k'; do
    refused "$k='$v'" "$k must be an absolute path" "POCKET_$K=$v"
    check "$k='$v': the value is not repeated" "$(says "$v")" 0
  done
  refused "$k with a newline" "$k has a control character" "POCKET_$K=/k$(printf '\na')"
done

# 7: ~/ is expanded in state_dir only
conf 'state_dir=~/x\nnotify_host=~/h\n'
check "~/ in state_dir is the home folder" "$(load -- state_dir)" "$H/x"
check "~/ in another value stays" "$(load -- notify_host)" "~/h"
check "~/ from the environment is expanded too" "$(load 'POCKET_STATE_DIR=~/y' -- state_dir)" "$H/y"
conf 'state_dir=/a/~/b\n'
check "a ~ that does not lead stays" "$(load -- state_dir)" "/a/~/b"
conf 'state_dir=$HOME/b\n'
check "\$HOME stays as text" "$(load -- state_dir)" '$HOME/b'

# 8: nothing in a value is ever run
cd "$T" || exit 1
conf 'state_dir=$(touch ran1)`touch ran2`\nnotify_command=/n;touch ran3\n'
check "a command substitution is kept as text" "$(load -- state_dir)" '$(touch ran1)`touch ran2`'
check "a semicolon is kept as text" "$(load -- notify_command)" '/n;touch ran3'
printf '$(touch ran4):*\n`touch ran5`\n' > "$DENY"; chmod 600 "$DENY"
check "deny entries are kept as text" "$(load -- deny)" '$(touch ran4):*|`touch ran5`|'
check "nothing ran" "$(ls "$T" | grep -c '^ran')" 0
cd "$here" || exit 1

# 9: the deny file
noconf
printf '# mine\n\n  curl:*  \r\nkubectl delete*' > "$DENY"; chmod 600 "$DENY"
check "deny entries, trimmed, comments skipped, last line with no newline" "$(load -- deny)" "curl:*|kubectl delete*|"
printf 'Of\357\254\201ce\tKeepCase\n' > "$DENY"
check "a deny entry folds its command name and preserves the rest" "$(load -- deny)" $'office\tKeepCase|'
printf 'curl:*\n' > "$T/deny2"; chmod 600 "$T/deny2"; printf 'wget:*\n' > "$DENY"
check "POCKET_DENY names the deny file" "$(load POCKET_DENY="$T/deny2" -- deny)" "curl:*|"
printf '/usr/bin/curl:*\n' > "$DENY"
refused "a deny entry whose first word is a path" "line 1: the first word must be a command name"
noconf; mkdir "$DENY"
refused "a deny file that is a folder" "unreadable or not a file"
rmdir "$DENY"

# 10: pocket's two verb lists, and a bad config refuses every verb
pocket=$here/../bin/pocket
export POCKET_LIB=$here/../lib
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$H"
SSH_LIST='verbs: on off state show card full hash text run skip copy lob'
run_ssh() { env -i HOME="$H" PATH="$PATH" POCKET_TEST_PROCESS_TABLE="$POCKET_TEST_PROCESS_TABLE" POCKET_LIB="$POCKET_LIB" SSH_ORIGINAL_COMMAND="$1" "$pocket" --door >"$T/out" 2>&1; echo $?; }
run_local() { env -i HOME="$H" PATH="$PATH" POCKET_LIB="$POCKET_LIB" "$pocket" "$@" >"$T/out" 2>&1; echo $?; }
for v in ask result key shortcut ls ""; do
  check "over ssh, '$v' exits 2" "$(run_ssh "$v")" 2
  check "over ssh, '$v' lists the nine verbs" "$(grep -c -x -F "$SSH_LIST" "$T/out")" 1
done
check "locally, an unknown verb exits 2" "$(run_local run)" 2
check "locally, the list is today's seven, log, key, shortcut, where, push, lob and version" "$(grep -c -x -F 'verbs: on off state ask withdraw show result log key shortcut where push lob version' "$T/out")" 1
conf 'run_limit=abc\n'
for v in on off state show card full hash text run skip copy lob; do
  check "over ssh, a bad config refuses $v" "$(run_ssh "$v"):$(grep -c 'bad config' "$T/out")" "2:1"
done
for v in on off state ask withdraw show result key; do
  check "locally, a bad config refuses $v" "$(run_local "$v"):$(grep -c 'bad config' "$T/out")" "2:1"
done
# a bad config over the ssh door changes nothing: the queued entry stays pending and no flag is written
noconf; rm -rf "$H/.local/state"
id=$(printf 'touch %s/ran-door\n' "$T" | env -i HOME="$H" PATH="$PATH" POCKET_LIB="$POCKET_LIB" "$pocket" ask --item door-item --who test --why w)
h=$(env -i HOME="$H" PATH="$PATH" POCKET_LIB="$POCKET_LIB" "$pocket" show "$id" | head -1 | cut -d' ' -f2)
conf 'run_limit=abc\n'
before=$(cd "$H/.local/state" && find . -type f -exec cksum {} + | sort)
for c in on off "run $id $h" "skip $id"; do
  check "bad config over ssh: '${c%% *}' exits 2" "$(run_ssh "$c")" 2
done
check "and changed nothing" "$(cd "$H/.local/state" && find . -type f -exec cksum {} + | sort)" "$before"
check "the queued command did not run" "$([ -e "$T/ran-door" ] && echo ran || echo clean)" clean
noconf
check "with the config mended, the same run goes through" "$(run_ssh "run $id $h"):$([ -e "$T/ran-door" ] && echo ran)" "0:ran"
# a macOS-style temporary folder in a queued command is a path, not a secret (a run of 40 or more letters, digits and slashes)
mac_path=/var/folders/q7/abcdefghijklmnopqrstuvwxyz012345_x/T/tmp.AbC123/ran
noconf
check "a macOS temporary path is queued" "$(printf 'touch %s\n' "$mac_path" | env -i HOME="$H" PATH="$PATH" POCKET_LIB="$POCKET_LIB" "$pocket" ask --item mac-item --who test --why w 2>/dev/null | grep -c -E '^[0-9a-f]{8}$')" 1
exit $fail
