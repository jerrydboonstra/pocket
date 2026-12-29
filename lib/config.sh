# shellcheck shell=bash
# pocket's one parser for its config and deny files. Source it, then call pocket_config_load once. Written for bash 3.2 too.
#
# pocket_config_load returns 0 and sets the cfg_* variables below, or prints "pocket: bad config: <reason>" on stderr and
# returns 2. Loading runs nothing from a file or an environment value: the files are read line by line with `read`, never
# sourced or evaled, and no value is expanded except a leading ~/ in state_dir. `pocket push` later runs the two key command
# values, as the words they hold, without a shell.
#
#   cfg_state_dir cfg_run_limit cfg_kill_grace cfg_notify cfg_notify_host cfg_notify_command cfg_scratch_prefixes
#   cfg_shortcut_name cfg_send_address cfg_read_before_go cfg_attach_command cfg_attach_app cfg_handoff_app cfg_push_backend cfg_push_user_key_command cfg_push_app_token_command cfg_tell_command cfg_tell_names cfg_lob cfg_lob_keep_days
#   cfg_deny   the deny file's entries, in order (an array; read it as ${cfg_deny[@]+"${cfg_deny[@]}"})
#
# Precedence: built-in default < config file < environment. The one exception is tell_command: it is read only from
# the config file in the account's own home folder, never from the environment, a file POCKET_CONFIG names, or HOME. A key's environment name is POCKET_ plus the key in upper
# case; an empty value counts as unset. The PHONE_* names of the older phone script are read as aliases during 0.1.x, and
# POCKET_* beats PHONE_*.

_POCKET_KEYS="state_dir run_limit kill_grace notify notify_host notify_command scratch_prefixes shortcut_name send_address read_before_go attach_command attach_app handoff_app push_backend push_user_key_command push_app_token_command tell_command tell_names lob lob_keep_days"

_pocket_warn() { printf 'pocket: %s\n' "$(printf '%s' "$1" | tr -d '[:cntrl:]')" >&2; }
_pocket_bad() { printf 'pocket: bad config: %s\n' "$(printf '%s' "$1" | tr -d '[:cntrl:]')" >&2; return 2; }

_pocket_trim_left() { local s=$1; printf '%s' "${s#"${s%%[![:blank:]]*}"}"; }
_pocket_trim_right() { local s=$1; printf '%s' "${s%"${s##*[![:blank:]]}"}"; }

# Use the same fold for command names in the deny file and in the command text.
# Fold ASCII case, long s, sharp s, the Kelvin sign and the ligatures U+FB00 through U+FB06.
fold_case() {  # reads stdin and writes the folded text, matching UTF-8 bytes
  LC_ALL=C sed -e 'y/ABCDEFGHIJKLMNOPQRSTUVWXYZ/abcdefghijklmnopqrstuvwxyz/' \
    -e $'s/\xc5\xbf/s/g' -e $'s/\xc3\x9f/ss/g' -e $'s/\xe1\xba\x9e/ss/g' -e $'s/\xe2\x84\xaa/k/g' \
    -e $'s/\xef\xac\x80/ff/g' -e $'s/\xef\xac\x81/fi/g' -e $'s/\xef\xac\x82/fl/g' -e $'s/\xef\xac\x83/ffi/g' \
    -e $'s/\xef\xac\x84/ffl/g' -e $'s/\xef\xac[\x85\x86]/st/g'
}

# _pocket_file_ok <path>: 0 the file is there and may be read; 1 there is no such file; 2 it is refused (reason printed).
# As sshd checks authorized_keys: owned by the running user, not writable by group or others.
_pocket_file_ok() {
  local f=$1 dir open
  if [ ! -e "$f" ] && [ ! -L "$f" ]; then
    case $f in */*) dir=${f%/*} ;; *) dir=. ;; esac
    # a folder we may not search hides whether the file is there: that is unreadable, not missing
    if [ -d "${dir:-/}" ] && [ ! -x "${dir:-/}" ]; then _pocket_bad "$f is unreadable"; return 2; fi
    return 1
  fi
  [ -f "$f" ] && [ -r "$f" ] || { _pocket_bad "$f is unreadable or not a file"; return 2; }
  [ -O "$f" ] || { _pocket_bad "$f is not owned by you"; return 2; }
  open=$(find -H "$f" -prune \( -perm -020 -o -perm -002 \) -print) || { _pocket_bad "$f: cannot read its mode"; return 2; }
  [ -z "$open" ] || { _pocket_bad "$f is writable by group or others (chmod go-w)"; return 2; }
  return 0
}

_pocket_read_config() {  # path
  local f=$1 line key value n=0 seen=" " warned=" " rc
  _pocket_file_ok "$f"; rc=$?
  [ $rc -eq 1 ] && return 0
  [ $rc -eq 0 ] || return 2
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line=${line%$'\r'}
    case $(_pocket_trim_left "$line") in ''|'#'*) continue ;; esac
    case $line in *=*) ;; *) _pocket_bad "$f line $n: not a key=value line"; return 2 ;; esac
    key=$(_pocket_trim_right "$(_pocket_trim_left "${line%%=*}")")
    value=$(_pocket_trim_left "${line#*=}"; printf x); value=${value%x}
    # an empty key, or one holding a space or tab, is a malformed line, not a newer setting: it still refuses
    case $key in ''|*[[:blank:]]*) _pocket_bad "$f line $n: unknown key '$key'"; return 2 ;; esac
    # a key this pocket doesn't know is likely a newer pocket's setting: warn and skip it, so the rest still loads
    case " $_POCKET_KEYS " in *" $key "*) ;; *)
        case $warned in *" $key "*) ;; *) _pocket_warn "config line $n: unknown key '$key', ignored (a newer pocket's setting?)"; warned="$warned$key " ;; esac
        continue ;;
    esac
    case $seen in *" $key "*) _pocket_bad "$f line $n: repeated key '$key'"; return 2 ;; esac
    seen="$seen$key "
    printf -v "cfg_$key" '%s' "$value"
  done < "$f"
  return 0
}

_pocket_read_env() {
  local key name
  # the PHONE_* aliases first, so a POCKET_* value written after them wins
  [ -z "${PHONE_STATE_DIR:-}" ] || cfg_state_dir=$PHONE_STATE_DIR
  [ -z "${PHONE_RUN_LIMIT:-}" ] || cfg_run_limit=$PHONE_RUN_LIMIT
  [ -z "${PHONE_KILL_GRACE:-}" ] || cfg_kill_grace=$PHONE_KILL_GRACE
  [ -z "${PHONE_NOTIFY_HOST:-}" ] || cfg_notify_host=$PHONE_NOTIFY_HOST
  # phone reads PHONE_NOTIFY as: off sends nothing, any other value sends
  if [ -n "${PHONE_NOTIFY:-}" ]; then
    if [ "$PHONE_NOTIFY" = off ]; then cfg_notify=none; else cfg_notify=command; fi
  fi
  for key in $_POCKET_KEYS; do
    name=POCKET_$(printf '%s' "$key" | tr '[:lower:]' '[:upper:]')
    [ -z "${!name:-}" ] || printf -v "cfg_$key" '%s' "${!name}"
  done
}

_pocket_check_values() {
  local LC_ALL=C key value p rest
  local -a prefixes
  [ -n "$cfg_state_dir" ] || { _pocket_bad "state_dir is empty"; return 2; }
  for key in run_limit kill_grace; do
    value=cfg_$key; value=${!value}
    [[ $value =~ ^[1-9][0-9]{0,8}$ ]] || { _pocket_bad "$key must be a positive whole number, not '$value'"; return 2; }
  done
  case $cfg_notify in none|command|pushover) ;; *) _pocket_bad "notify must be none, command or pushover, not '$cfg_notify'"; return 2 ;; esac
  case $cfg_lob in on|off) ;; *) _pocket_bad "lob must be on or off, not '$cfg_lob'"; return 2 ;; esac
  # a whole number from 1 to 365, by pattern before any arithmetic (014 would be octal)
  [[ $cfg_lob_keep_days =~ ^[1-9][0-9]{0,2}$ ]] && [ "$cfg_lob_keep_days" -le 365 ] || { _pocket_bad "lob_keep_days must be a whole number from 1 to 365, not '$cfg_lob_keep_days'"; return 2; }
  case $cfg_push_backend in pushover|none) ;; *) _pocket_bad "push_backend must be pushover or none, not '$cfg_push_backend'"; return 2 ;; esac
  # a key command's words are run as they are, without a shell. Its value is never repeated: a key pasted there stays out of the output
  for key in push_user_key_command push_app_token_command; do
    value=cfg_$key; value=${!value}
    case $value in *[[:cntrl:]]*) _pocket_bad "$key has a control character"; return 2 ;; esac
    case $value in ''|/*) ;; *) _pocket_bad "$key must be an absolute path (no ~ or \$HOME), then its arguments"; return 2 ;; esac
  done
  # the host is an argument to ssh: one starting with - would be read as an option
  case $cfg_notify_host in -*|*[[:space:][:cntrl:]]*) _pocket_bad "notify_host must be a host name, not '$cfg_notify_host'"; return 2 ;; esac
  case $cfg_notify_command in
    ''|/*) ;;
    *) _pocket_bad "notify_command must be an absolute path (no ~ or \$HOME), not '$cfg_notify_command'"; return 2 ;;
  esac
  case $cfg_tell_command in *[[:cntrl:]]*) _pocket_bad "tell_command has a control character"; return 2 ;; esac
  case $cfg_tell_command in
    ''|/*) ;;
    *) _pocket_bad "tell_command must be an absolute path (no ~ or \$HOME)"; return 2 ;;
  esac
  if [ "$cfg_notify" = command ]; then
    [ -n "$cfg_notify_host" ] || { _pocket_bad "notify=command needs notify_host"; return 2; }
    [ -n "$cfg_notify_command" ] || { _pocket_bad "notify=command needs notify_command"; return 2; }
  fi
  # a recursive rm is allowed under these folders, so each one must be a folder strictly inside a temp folder
  case $cfg_scratch_prefixes in *[[:cntrl:]]*) _pocket_bad "scratch_prefixes has a control character"; return 2 ;; esac
  read -ra prefixes <<< "$cfg_scratch_prefixes"
  for p in ${prefixes[@]+"${prefixes[@]}"}; do
    case $p in
      /tmp/?*/) rest=${p#/tmp/} ;;
      /private/tmp/?*/) rest=${p#/private/tmp/} ;;
      *) _pocket_bad "scratch_prefixes: '$p' is not a folder inside /tmp/ or /private/tmp/ ending in /"; return 2 ;;
    esac
    case /$rest in *//*|*/./*|*/../*) _pocket_bad "scratch_prefixes: '$p' has an empty, . or .. part"; return 2 ;; esac
  done
  [[ $cfg_shortcut_name =~ ^[A-Za-z0-9\ _-]+$ ]] || { _pocket_bad "shortcut_name may hold letters, digits, space, _ and - only"; return 2; }
  case $cfg_read_before_go in on|off) ;; *) _pocket_bad "read_before_go must be on or off"; return 2 ;; esac
  for key in attach_command attach_app handoff_app; do
    value=cfg_$key; value=${!value}
    case $value in ''|*[[:cntrl:]]*) _pocket_bad "$key must be nonempty with no control characters"; return 2 ;; esac
    [ -n "$(_pocket_trim_right "$(_pocket_trim_left "$value")")" ] || { _pocket_bad "$key must not be blank"; return 2; }
  done
  [[ $cfg_attach_app =~ ^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$ ]] || { _pocket_bad "attach_app must be an app bundle identifier"; return 2; }
  [[ $cfg_handoff_app =~ ^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$ ]] || { _pocket_bad "handoff_app must be an app bundle identifier"; return 2; }
  return 0
}

# Extra never-queue entries, one per line, in the built-in list's syntax. A missing file adds none.
_pocket_read_deny() {  # path
  local f=$1 line first folded n=0 rc
  cfg_deny=()
  _pocket_file_ok "$f"; rc=$?
  [ $rc -eq 1 ] && return 0
  [ $rc -eq 0 ] || return 2
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line=$(_pocket_trim_right "$(_pocket_trim_left "${line%$'\r'}")")
    case $line in ''|'#'*) continue ;; esac
    # pocket compares a command by its name without the folder, so an entry whose first word has one would never match
    first=${line%%[[:blank:]]*}
    case $first in */*) _pocket_bad "$f line $n: the first word must be a command name, not a path"; return 2 ;; esac
    folded=$(printf '%s' "$first" | fold_case) || { _pocket_bad "$f line $n: cannot normalize the command name"; return 2; }
    cfg_deny+=("$folded${line:${#first}}")
  done < "$f"
  return 0
}

# The account's own home folder, from the user database: HOME is the caller's to set. Tests append a redefinition of this
# function to a temporary copy of this file.
_pocket_account_home() {
  local u h
  u=$(/usr/bin/id -un) && [[ $u =~ ^[A-Za-z0-9._][A-Za-z0-9._-]*$ ]] || return 1   # not through PATH; a name can't be `-` or `+`
  h=$(eval "printf '%s' ~$u" 2>/dev/null) || return 1
  case $h in /?*) printf '%s' "$h" ;; *) return 1 ;; esac
}

pocket_config_load() {
  local uid
  uid=$(id -u) || { _pocket_bad "cannot read your user id"; return 2; }
  cfg_state_dir='~/.local/state/pocket'
  cfg_run_limit=120
  cfg_kill_grace=5
  cfg_notify=none
  cfg_notify_host=
  cfg_notify_command=
  cfg_scratch_prefixes="/private/tmp/claude-$uid/ /tmp/claude-$uid/"
  cfg_shortcut_name=Pocket
  # shellcheck disable=SC2034 # consumed by shortcut make only
  cfg_send_address=
  cfg_read_before_go=off
  # shellcheck disable=SC2034 # consumed by bin/pocket
  cfg_attach_command="tmux attach -t"
  cfg_attach_app=com.apple.Terminal
  # shellcheck disable=SC2034 # consumed by bin/pocket
  cfg_handoff_app=com.crystalnix.ServerAuditor   # Termius on iPhone and iPad (App Store lookup id 549039908)
  cfg_push_backend=pushover
  cfg_tell_command=
  # the pattern a --when-done name must match in full; empty is no check. Only `ask` reads it, and a pattern that isn't valid is
  # refused there, never here: a typo must not stop every verb.
  # shellcheck disable=SC2034 # read by ask in bin/pocket.d
  cfg_tell_names=
  cfg_lob=off
  cfg_lob_keep_days=14
  # shellcheck disable=SC2034 # read by name in bin/pocket
  cfg_push_user_key_command=
  # shellcheck disable=SC2034 # read by name in bin/pocket
  cfg_push_app_token_command=
  _pocket_read_config "${POCKET_CONFIG:-$HOME/.config/pocket/config}" || return 2
  _pocket_read_env
  # tell_command runs a program with no tap, so only the account's own config file sets it: not POCKET_TELL_COMMAND, not
  # a file POCKET_CONFIG names, and not the folder HOME names, all of which the caller chooses.
  cfg_tell_command=$( cfg_tell_command=; local acct; acct=$(_pocket_account_home) && _pocket_read_config "$acct/.config/pocket/config" > /dev/null 2>&1 && printf '%s' "$cfg_tell_command" )
  case $cfg_state_dir in '~/'*) cfg_state_dir=$HOME/${cfg_state_dir#??} ;; esac
  _pocket_check_values || return 2
  _pocket_read_deny "${POCKET_DENY:-$HOME/.config/pocket/deny}" || return 2
  return 0
}
