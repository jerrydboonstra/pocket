#!/usr/bin/env bash
# Installer's optional tell-meow setup, under a scratch account with no real meow in its paths. Bash 3.2 compatible.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d /tmp/pocket.XXXXXX) || exit 1
# Use the physical spelling so a relative queue path resolved by the installer matches on macOS too.
T=$(cd -P "$T" && pwd) || exit 1; trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
C=$T/copy; H=$T/home; cfgdir=$H/.config/pocket; config=$cfgdir/config; queues=$cfgdir/tell-queues
program=$H/.local/share/pocket/tell-meow
# the pattern --tell-meow writes: meow's own <host>:<session>, or one of meow's role words, whole (checked by ask)
names='[A-Za-z0-9._-]+:[A-Za-z0-9._-]+|worker|reviewer|associate|orchestrator|coordinator|solo|planner|integrator|chief|contact|owner'
nl="tell_names=$names"
mkdir -p "$C" "$T/path" "$T/with-meow" "$T/run-bin" "$T/tmp" "$T/queue" "$T/queue one" "$T/queue two" "$T/earlier" "$T/line"$'\n'"break" "$T/trailing"$'\n'
cp -R "$root/install.sh" "$root/VERSION" "$root/bin" "$root/lib" "$root/assets" "$root/examples" "$C/" || exit 1
printf '\n_pocket_account_home() { printf %%s "%s"; }\n' "$H" >> "$C/lib/config.sh"

# Check the production path against the path whendone_fire passes. In the temporary copy alone replace the fixed
# system folders with an empty directory, so even a host with meow installed system-wide can exercise both cases.
# shellcheck source=tests/helpers/assembled.bash
. "$root/tests/helpers/assembled.bash"
pocket_tell_path=$(sed -n '/^whendone_fire()/,/^}/ s/.* PATH="\([^" ]*\)".*/\1/p' "$(assembled_pocket "$root/bin/pocket")")
installer_tell_path=$(sed -n 's/^[[:blank:]]*tell_path="\([^" ]*\)".*/\1/p' "$root/install.sh")
check "tell path: whendone_fire supplies a path" "$([ -n "$pocket_tell_path" ] && echo yes)" yes
check "tell path: installer matches whendone_fire" "$installer_tell_path" "$pocket_tell_path"
fixed_dirs=${pocket_tell_path%:*}
if [ -n "$fixed_dirs" ]; then
  sed "s|$fixed_dirs:|$T/run-bin:|g" "$C/install.sh" > "$T/install-copy"
  cat "$T/install-copy" > "$C/install.sh"
fi

# Only the tools used by the installer and loader are visible, including the bash selected by the suite.
for tool in bash awk basename cat chmod cmp cp cut date dirname env find grep head id install ln mkdir mktemp mv readlink realpath rm rmdir sed sort stat tail touch tr wc; do
  file=$(command -v "$tool") || continue
  ln -s "$file" "$T/path/$tool" || exit 1
done
[ ! -e "$(command -v bash).no-homebrew" ] || : > "$T/path/bash.no-homebrew"
printf '#!/bin/sh\necho called >> "%s"\nexit 1\n' "$T/meow-called" > "$T/with-meow/meow"
chmod 755 "$T/with-meow/meow"
shell_with_meow=$T/with-meow:$T/path
shell_path=$T/path

fresh() {
  rm -rf "$H"; mkdir -p "$H/.local/bin"
  cp "$T/with-meow/meow" "$H/.local/bin/meow"
  install_home=$H
  run_dir=$T
  caller_env=()
}
# A file's bytes, mode, inode and mtime, and every directory and symlink. Directory mtimes can change when put creates
# and removes its temporary files; a refusal must still leave all of the names and contents as they were.
snap() {
  python3 -I - "$H" <<'PY'
import hashlib
import os
import pathlib
import stat
import sys
home = pathlib.Path(sys.argv[1])
for p in sorted(home.rglob("*")):
    info = p.lstat()
    row = [str(p.relative_to(home)), str(info.st_mode)]
    if stat.S_ISLNK(info.st_mode):
        row.append(os.readlink(p))
    elif stat.S_ISREG(info.st_mode):
        row.extend([str(info.st_ino), str(info.st_mtime_ns), hashlib.sha256(p.read_bytes()).hexdigest()])
    print(repr(row))
PY
}
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
# The command inherits a readable stdin. An unattended install must finish without consuming even a line of it.
printf 'stdin must stay unread\n' > "$T/input"
run() {  # case name, PATH, installer args
  local name=$1 run_path=$2 remaining; shift 2
  {
    (cd "$run_dir" && env -i HOME="$install_home" PATH="$run_path" TMPDIR="$T/tmp" \
      ${caller_env[@]+"${caller_env[@]}"} bash "$C/install.sh" "$@") > "$T/out" 2>&1
    rc=$?
    remaining=$(cat)
  } < "$T/input"
  check "$name: never reads stdin" "$remaining" 'stdin must stay unread'
}
has() { grep -c -F -e "$1" "$T/out"; }
load() {
  # shellcheck disable=SC2016 # the child loads the installed library and reads its variables
  env -i HOME="$H" PATH="$shell_path" bash -c '. "$1"; pocket_config_load && printf "%s\n%s\n" "$cfg_tell_command" "$cfg_run_limit"' _ "$H/.local/share/pocket/lib/config.sh"
}

# 2: setup preserves the queue list and config, even through links, and ignores caller config overrides.
fresh; mkdir -p "$cfgdir"
oldconfig=$'# keep this comment\nrun_limit=77\nnotify=none'
oldqueues=$(printf '# keep this list\n%s/earlier\n\n%s/queue one' "$T" "$T")
printf '%s\n' "$oldconfig" > "$H/config-target"; chmod 640 "$H/config-target"
printf '%s\n' "$oldqueues" > "$H/queues-target"; chmod 640 "$H/queues-target"
ln -s ../../config-target "$config"; ln -s ../../queues-target "$queues"
printf 'tell_command=/other/program\n' > "$T/other-config"; chmod 600 "$T/other-config"
printf "/not-a-command\n" > "$T/other-deny"; chmod 600 "$T/other-deny"
caller_env=("POCKET_CONFIG=$T/other-config" "POCKET_DENY=$T/other-deny" POCKET_RUN_LIMIT=invalid PHONE_NOTIFY=command)
run setup "$shell_path" --tell-meow "$T/queue one" 'queue two'
check "setup: exit" "$rc" 0
check "setup: installs the executable program" "$([ -x "$program" ] && cmp -s "$program" "$root/examples/tell-meow" && echo yes)" yes
check "setup: program mode" "$(mode_of "$program" 2>/dev/null)" 755
check "setup: keeps order and appends each new absolute directory once" "$(cat "$queues")" "$oldqueues"$'\n'"$T/queue two"
check "setup: preserves the config contents and adds the line" "$(cat "$config")" "$oldconfig"$'\n'"$nl"$'\n'"tell_command=$program"
check "setup: keeps the config link" "$(readlink "$config")" ../../config-target
check "setup: keeps the queue list link" "$(readlink "$queues")" ../../queues-target
check "setup: preserves the config mode" "$(mode_of "$H/config-target")" 640
check "setup: preserves the queue list mode" "$(mode_of "$H/queues-target")" 640
backups=0
for f in "$cfgdir"/* "$cfgdir"/.[!.]*; do
  if [ -f "$f" ] && [ ! -L "$f" ] && [ "$(cat "$f")" = "$oldconfig" ]; then backups=$((backups + 1)); fi
done
check "setup: retains one backup beside the config" "$backups" 1
check "setup: installed loader reads the program and the old run limit" "$(load 2>/dev/null)" "$program"$'\n'77
for text in 'pocket ask' '--when-done' 'true' 'pocket withdraw' 'pocket result' 'when-done: ran, exit 0'; do
  check "setup: prints the manual check ($text)" "$([ "$(has "$text")" -ge 1 ] && echo yes)" yes
done
before=$(snap)
run repeat "$shell_path" --tell-meow "$T/queue one" 'queue two'
check "repeat: exit" "$rc" 0
check "repeat: changes no file" "$(snap)" "$before"
run 'reuse listed queues' "$shell_path" --tell-meow
check "reuse listed queues: exit" "$rc" 0
check "reuse listed queues: changes no file" "$(snap)" "$before"

fresh
run 'new config with meow only on tell path' "$shell_path" --tell-meow "$T/queue one" "$T/queue two"
check "new config: exit" "$rc" 0
check "new config: its two lines, tell_names first" "$(cat "$config" 2>/dev/null)" "$nl"$'\n'"tell_command=$program"
check "new config: private mode" "$(mode_of "$config" 2>/dev/null)" 600
check "new config: both folders in order" "$(cat "$queues" 2>/dev/null)" "$T/queue one"$'\n'"$T/queue two"

fresh; mkdir -p "$cfgdir"
printf '%s\n' "$T/queue one" > "$queues"
run 'setup from existing list' "$shell_path" --tell-meow
check "setup from existing list: exit" "$rc" 0
check "setup from existing list: leaves queue list" "$(cat "$queues")" "$T/queue one"
check "setup from existing list: enables program" "$(cat "$config" 2>/dev/null)" "$nl"$'\n'"tell_command=$program"

# Appending must preserve the last line, even without a terminating newline.
fresh; mkdir -p "$cfgdir"
printf 'run_limit=77' > "$config"
printf '%s' "$T/queue one" > "$queues"
run 'unterminated last lines' "$shell_path" --tell-meow "$T/queue two"
check "unterminated last lines: exit" "$rc" 0
check "unterminated last lines: config has two separate lines" "$(cat "$config")" "run_limit=77"$'\n'"$nl"$'\n'"tell_command=$program"
check "unterminated last lines: queue list has two separate lines" "$(cat "$queues")" "$T/queue one"$'\n'"$T/queue two"
check "unterminated last lines: the loader accepts the config" "$(load 2>/dev/null)" "$program"$'\n'77

fresh; mkdir -p "$cfgdir" "$T/elsewhere/queue"
printf '%s\n' "$T/queue one" > "$queues"
caller_env=("CDPATH=$T/elsewhere")
run 'whole queue names' "$shell_path" --tell-meow queue "$T/queue"
check "whole queue names: exit" "$rc" 0
check "whole queue names: prefix is distinct, duplicate appended once, CDPATH ignored" "$(cat "$queues")" "$T/queue one"$'\n'"$T/queue"

fresh; mkdir -p "$H/.local/bin"
printf '#!/bin/sh\necho foreign-phone\n' > "$H/.local/bin/phone"; chmod 755 "$H/.local/bin/phone"
run 'force and setup' "$shell_path" --force --tell-meow "$T/queue one"
check "force and setup: exit" "$rc" 0
check "force and setup: replaces the foreign wrapper" "$(sed -n 2p "$H/.local/bin/phone")" "exec $H/.local/bin/pocket \"\$@\""
check "force and setup: enables program" "$(cat "$config" 2>/dev/null)" "$nl"$'\n'"tell_command=$program"
check "force and setup: records queue" "$(cat "$queues" 2>/dev/null)" "$T/queue one"

# Disabling delivery and enabling it again must keep the earlier backup, even if the new config differs.
backup_count() {  # path of the expected old config
  local f n=0
  for f in "$cfgdir"/* "$cfgdir"/.[!.]*; do
    if [ "$f" != "$config" ] && [ -f "$f" ] && [ ! -L "$f" ] && cmp -s "$f" "$1"; then n=$((n + 1)); fi
  done
  printf '%s' "$n"
}
fresh; mkdir -p "$cfgdir"
printf 'run_limit=77\n' > "$config"; cp "$config" "$T/first-config"
run 'first enable' "$shell_path" --tell-meow "$T/queue one"
check "first enable: exit" "$rc" 0
check "first enable: first backup intact" "$(backup_count "$T/first-config")" 1
sed '/^tell_command=/d' "$config" > "$T/disabled-config"
cat "$T/disabled-config" > "$config"
printf '# edited after disabling delivery\n' >> "$config"; cp "$config" "$T/second-config"
run 'enable again' "$shell_path" --tell-meow "$T/queue one"
check "enable again: exit" "$rc" 0
check "enable again: first backup still intact" "$(backup_count "$T/first-config")" 1
check "enable again: second backup intact" "$(backup_count "$T/second-config")" 1

# tell_names: written with tell_command, also on a rerun when tell_command is already ours, never twice, and a line the
# user wrote (spaces, an empty value) is kept. A commented line is not a line. One backup, made before the first append.
tn_count() { grep -c -E '^[[:blank:]]*tell_names[[:blank:]]*=' "$config"; }
fresh; mkdir -p "$cfgdir"; printf 'run_limit=77\ntell_command=%s\n' "$program" > "$config"; cp "$config" "$T/upgrade-config"
printf '%s\n' "$T/queue one" > "$queues"
run 'rerun with our tell_command and no tell_names' "$shell_path" --tell-meow
check "rerun: exit" "$rc" 0
check "rerun: tell_names appended, tell_command kept" "$(cat "$config")" "$(cat "$T/upgrade-config")"$'\n'"$nl"
check "rerun: one backup of the old config" "$(backup_count "$T/upgrade-config")" 1
before=$(snap)
run 'second rerun' "$shell_path" --tell-meow
check "second rerun: exit" "$rc" 0
check "second rerun: changes nothing, no second backup" "$(snap)" "$before"
check "second rerun: one tell_names line" "$(tn_count)" 1
for mine in 'tell_names=mac:.*' '  tell_names = x' 'tell_names='; do
  fresh; mkdir -p "$cfgdir"; printf '%s\n' "$mine" > "$config"
  run "a tell_names you wrote ($mine)" "$shell_path" --tell-meow "$T/queue one"
  check "kept ($mine): exit" "$rc" 0
  check "kept ($mine): your line stays, the only one" "$(tn_count)" 1
  check "kept ($mine): tell_command added after it" "$(cat "$config")" "$mine"$'\n'"tell_command=$program"
done
fresh; mkdir -p "$cfgdir"; printf '# tell_names=old\n' > "$config"
run 'a commented tell_names' "$shell_path" --tell-meow "$T/queue one"
check "commented: exit" "$rc" 0
check "commented: a real line is added" "$(cat "$config")" $'# tell_names=old\n'"$nl"$'\n'"tell_command=$program"
# the installed pocket, against the config the installer wrote: the short name is refused, the full and role names are taken
fresh; run 'config for the real ask' "$shell_path" --tell-meow "$T/queue one"
asked() {  # session name -> exit code of the real ask, its output in $T/ask-out
  printf 'true\n' | env -i HOME="$H" PATH="$shell_path:/usr/bin:/bin" POCKET_STATE_DIR="$T/ask-state" POCKET_NOTIFY=none \
    "$H/.local/bin/pocket" ask --item tn-item --who test:asker --why testing --does check --when-done "$1" > "$T/ask-out" 2>&1
}
asked build-bot; check "real ask: build-bot refused" "$?" 2
check "real ask: the refusal names tell_names" "$(grep -c tell_names "$T/ask-out")" 1
for ok in mac:build-bot planner; do
  asked "$ok"; check "real ask: $ok taken" "$?" 0
  "$H/.local/bin/pocket" withdraw "$(head -1 "$T/ask-out" | tr -dc 'a-f0-9')" --who test:asker > /dev/null 2>&1
done

# 3: each distinct refusal has one diagnostic and changes nothing, even if normal install files are absent.
refused() {  # case, diagnostic text (regex), PATH, args
  local name=$1 why=$2 run_path=$3 before; shift 3
  before=$(snap)
  run "$name" "$run_path" --tell-meow "$@"
  check "$name: exit 1" "$rc" 1
  check "$name: one diagnostic line" "$(awk 'END {print NR+0}' "$T/out")" 1
  check "$name: says why" "$(grep -c -i -E -e "$why" "$T/out")" 1
  check "$name: nothing changed" "$(snap)" "$before"
}
fresh; rm "$H/.local/bin/meow"
refused 'no meow' 'meow.*PATH|PATH.*meow' "$shell_path" "$T/queue one"
fresh; rm "$H/.local/bin/meow"
refused 'meow only on installing shell PATH' 'meow.*PATH|PATH.*meow' "$shell_with_meow" "$T/queue one"
check "shell-only meow: diagnostic names the tell path" "$(has "$T/run-bin:$H/.local/bin")" 1
check "shell-only meow: suggests linking into .local/bin" "$(grep -c -i -E 'link.*\.local/bin' "$T/out")" 1
fresh; refused 'missing queue folder' 'missing-queue' "$shell_path" "$T/queue one" "$T/missing-queue"
fresh; refused 'line break in folder' 'line break|newline|control character' "$shell_path" "$T/line"$'\n'"break"
fresh; run_dir=$T/trailing$'\n'
refused 'line break in resolved folder' 'line break|newline|control character' "$shell_path" .
fresh; mkdir -p "$cfgdir"; printf '# no queue\n\nrelative\n' > "$queues"
refused 'no listed queue' 'queue|folder' "$shell_path"
fresh; mkdir -p "$cfgdir"; printf 'tell_command=/other/program\n' > "$config"
refused 'other tell command' 'tell_command' "$shell_path" "$T/queue one"
check "other tell command: names the config file" "$(has "$config")" 1
fresh; mkdir -p "$cfgdir"; printf 'tell_command=\n' > "$config"
refused 'empty tell command' 'tell_command' "$shell_path" "$T/queue one"
check "empty tell command: names the config file" "$(has "$config")" 1
fresh; mkdir -p "$cfgdir"; printf '  tell_command = \n' > "$config"
refused 'spaced empty tell command' 'tell_command' "$shell_path" "$T/queue one"
check "spaced empty tell command: names the config file" "$(has "$config")" 1
fresh; mkdir -p "$cfgdir"; printf 'run_limit=0\n' > "$config"
refused 'bad config' 'config|run_limit' "$shell_path" "$T/queue one"
fresh; mkdir -p "$cfgdir"; printf 'run_limit=0\n' > "$config"
printf 'run_limit=77\n' > "$T/good-config"; chmod 600 "$T/good-config"
caller_env=("POCKET_CONFIG=$T/good-config")
refused 'bad account config despite good caller config' 'config|run_limit' "$shell_path" "$T/queue one"
fresh; install_home=$H/other; mkdir -p "$install_home"
refused 'different HOME' 'HOME|account.*home' "$shell_path" "$T/queue one"

fresh; mkdir -p "$cfgdir"; ln -s ../../missing-list "$queues"
refused 'dangling queue list link' 'tell-queues' "$shell_path" "$T/queue one"
fresh; mkdir -p "$cfgdir" "$H/list-folder"; ln -s ../../list-folder "$queues"
refused 'queue list link to a folder' 'tell-queues' "$shell_path" "$T/queue one"
if [ "$(id -u)" != 0 ]; then
  fresh; mkdir -p "$cfgdir"; printf 'run_limit=77\n' > "$H/config-target"; chmod 400 "$H/config-target"
  ln -s ../../config-target "$config"
  refused 'read-only config link' 'config' "$shell_path" "$T/queue one"
  fresh; mkdir -p "$cfgdir"; printf '%s\n' "$T/queue one" > "$H/queues-target"; chmod 400 "$H/queues-target"
  ln -s ../../queues-target "$queues"
  refused 'read-only queue list link' 'tell-queues' "$shell_path" "$T/queue two"
  # tell_command is already ours, tell_names is missing, the queue list exists and the config folder can't take a backup:
  # refused before anything is installed
  fresh; mkdir -p "$cfgdir"; printf 'tell_command=%s\n' "$program" > "$config"; printf '%s\n' "$T/queue one" > "$queues"
  chmod 500 "$cfgdir"
  refused 'tell_names missing and the config folder is read-only' 'writable' "$shell_path" "$T/queue one"
  chmod 700 "$cfgdir"
else
  echo 'skipped read-only link cases: running as root'
fi

# Simulate a queue list becoming unwritable after preflight, as put installs the program. A setup that fails here
# must leave tell_command unset. The marker proves the failure was injected after preflight, rather than at parsing.
fresh; mkdir -p "$cfgdir" "$T/fail-path"
printf '%s\n' "$T/queue one" > "$queues"
cat > "$T/fail-path/mv" <<EOS
#!/bin/sh
"$(command -v mv)" "\$@" || exit \$?
for last in "\$@"; do :; done
if [ "\$last" = "$program" ]; then
  rm -f "$queues" && mkdir "$queues" && : > "$T/queue-write-blocked"
fi
EOS
chmod 755 "$T/fail-path/mv"
run 'queue write fails after preflight' "$T/fail-path:$shell_path" --tell-meow "$T/queue two"
check "queue write fails after preflight: injection ran" "$([ -f "$T/queue-write-blocked" ] && echo yes)" yes
check "queue write fails after preflight: failed" "$([ "$rc" != 0 ] && echo yes)" yes
check "queue write fails after preflight: leaves delivery off" "$(! grep -q -E '^[[:blank:]]*tell_command[[:blank:]]*=' "$config" 2>/dev/null && echo yes)" yes

# 4: plain installs always work; only a usable account config with no tell_command and meow on PATH gets the offer.
plain() {  # case, PATH, expected number of offers
  local name=$1 run_path=$2 want=$3
  run "$name" "$run_path"
  check "$name: exit 0" "$rc" 0
  check "$name: offer count" "$(has './install.sh --tell-meow')" "$want"
}
fresh; plain 'plain with meow only on tell path' "$shell_path" 1
check "plain with meow only on tell path: no config written" "$([ ! -e "$cfgdir" ] && echo yes)" yes
fresh; rm "$H/.local/bin/meow"
plain 'plain without meow' "$shell_path" 0
fresh; rm "$H/.local/bin/meow"
plain 'plain with meow only on installing shell PATH' "$shell_with_meow" 0
fresh; mkdir -p "$cfgdir"; printf '# tell_command=/other/program\nrun_limit=77\n' > "$config"
plain 'plain with no tell command line' "$shell_path" 1
check "plain with no tell command line: preserves the file" "$(cat "$config")" $'# tell_command=/other/program\nrun_limit=77'
fresh; mkdir -p "$cfgdir"; printf 'tell_command=/other/program\n' > "$config"
plain 'plain with another tell command' "$shell_path" 0
fresh; mkdir -p "$cfgdir"; printf 'tell_command=\n' > "$config"
plain 'plain with an empty tell command' "$shell_path" 0
fresh; mkdir -p "$cfgdir"; printf '  tell_command = \n' > "$config"
plain 'plain with a spaced empty tell command' "$shell_path" 0
fresh; mkdir -p "$cfgdir"; printf 'run_limit=0\n' > "$config"
plain 'plain with bad config' "$shell_path" 0
fresh; install_home=$H/other; mkdir -p "$install_home"
plain 'plain with a different HOME' "$shell_path" 0
check "installer never calls meow" "$([ ! -e "$T/meow-called" ] && echo yes)" yes
exit "$fail"
