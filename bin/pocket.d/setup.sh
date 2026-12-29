# ---- key add: let one device public key into authorized_keys as ONE forced-command line:
#   restrict,command="<home>/.local/bin/pocket --door" ssh-ed25519 ...
# so the device can run only pocket's verbs. The device makes its own key (the Shortcuts action "Run Script Over SSH"
# holds it), so this takes the PUBLIC key and no private key ever exists here. The key must be exactly one line that
# ssh-keygen accepts. Safe to rerun: an old line is updated once. It only changes the key line; install.sh installs the program.
# Prints fingerprints, never key text.
key_die() { echo "pocket: key add: $1" >&2; exit 1; }
# key_lines <authorized_keys> <type> <blob> <bin> [rewrite]: one "<line number> fine|old|open" per matching key.
# rewrite emits the file with old commands updated, preserving other bytes. fine/old require one restrict, one
# command= naming <bin> --door, bare <bin> or phone beside it, and nothing else
# but from=, expiry-time= and the no- options below. Anything else, options that don't parse included, is open.
key_lines() {
  local final_nl=no
  [ "${5:-}" != rewrite ] || { [ -n "$(tail -c 1 "$1")" ] || final_nl=yes; }
  K_TYPE=$2 K_BLOB=$3 K_BIN=$4 K_PHONE=${4%/*}/phone K_ACTION=${5:-} K_NL=$final_nl LC_ALL=C awk '
    function cut_at(s, sep,    i, c, q) {   # where the first sep outside double quotes is; 0: none, -1: an open quote
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (c == "\\" && substr(s, i + 1, 1) == "\"") i++
        else if (c == "\"") q = !q
        else if (!q && index(sep, c)) return i
      }
      return q ? -1 : 0
    }
    function value(o,    v, rest) {          # the text of name="text"; "\001" when it is not that shape
      v = substr(o, index(o, "=") + 1)
      if (v !~ /^".*"$/ || length(v) < 2) return "\001"
      v = substr(v, 2, length(v) - 2); rest = v; gsub(/\\"/, "", rest)
      if (index(rest, "\"")) return "\001"
      gsub(/\\"/, "\"", v); return v
    }
    function quoted(v,    i, c, out) {
      for (i = 1; i <= length(v); i++) {
        c = substr(v, i, 1); out = out (c == "\"" ? "\\" : "") c
      }
      return "\"" out "\""
    }
    function fine(opts,    i, o, name, r, c, v, command) {
      newopts = ""; old = 0
      while (1) {
        i = cut_at(opts, ",")
        if (i < 0) return 0
        o = i ? substr(opts, 1, i - 1) : opts
        name = tolower(o); sub(/=.*/, "", name)
        if (tolower(o) == "restrict") r++
        else if (name == "command") {
          v = value(o); command = ENVIRON["K_BIN"] " --door"
          if (v != command && v != ENVIRON["K_BIN"] && v != ENVIRON["K_PHONE"]) return 0
          if (v != command) {
            old = 1
            o = substr(o, 1, index(o, "=")) quoted(command)
          }
          c++
        } else if (name == "from" || name == "expiry-time") { if (value(o) == "\001") return 0 }
        else if (tolower(o) !~ /^no-(agent-forwarding|port-forwarding|pty|user-rc|x11-forwarding)$/) return 0
        newopts = newopts (newopts == "" ? "" : ",") o
        if (!i) return r == 1 && c == 1
        opts = substr(opts, i + 1)
      }
    }
    {
      # Keep one pending record so a rewrite preserves the final newline without buffering the whole file.
      if (ENVIRON["K_ACTION"] == "rewrite") {
        if (NR > 1) printf "%s\n", pending
        pending = $0
      }
      line = $0; sub(/\r$/, "", line); sub(/^[ \t]+/, "", line)
      if (line == "" || line ~ /^#/) next
      opts = ""; rest = line
      if (line !~ /^(ssh-|ecdsa-|sk-|rsa-sha2-)/) {
        i = cut_at(line, " \t")
        if (i < 0) { if (index(line, ENVIRON["K_BLOB"])) print NR, "open"; next }
        if (!i) next
        opts = substr(line, 1, i - 1); rest = substr(line, i + 1); sub(/^[ \t]+/, "", rest)
      }
      split(rest, f, /[ \t]+/)
      if (f[1] ~ /^rsa-sha2-(256|512)$/) f[1] = "ssh-rsa"   # sshd reads both as an RSA key
      if (f[1] != ENVIRON["K_TYPE"] || f[2] != ENVIRON["K_BLOB"]) next
      state = (opts != "" && fine(opts)) ? (old ? "old" : "fine") : "open"
      if (ENVIRON["K_ACTION"] != "rewrite") print NR, state
      else if (state == "old") {
        match($0, /[^ \t]/); leading = RSTART - 1
        pending = substr($0, 1, leading) newopts substr($0, leading + length(opts) + 1)
      }
    }
    END {
      if (ENVIRON["K_ACTION"] == "rewrite" && NR) printf "%s%s", pending, (ENVIRON["K_NL"] == "yes" ? "\n" : "")
    }' "$1"
}
verb_key_add() {
  local bin auth keytext info fp ktype kblob lines="" open seen backup nl=""
  bin=${POCKET_BIN:-${PHONE_BIN:-$HOME/.local/bin/pocket}}
  auth=${POCKET_AUTHORIZED_KEYS:-${PHONE_AUTHORIZED_KEYS:-$HOME/.ssh/authorized_keys}}
  [ $# -eq 1 ] || key_die "give the device's public key file, or - for stdin"
  # sshd runs the forced command through your login shell ($SHELL -c), so the path goes into it unquoted: a space, quote,
  # $ or ; in it would be read as shell. Refuse such a path rather than write a line whose door never opens.
  [[ $bin =~ ^[A-Za-z0-9/._+-]+$ ]] ||
    key_die "nothing changed: the path to pocket, $(printf '%q' "$bin"), holds a character other than letters, digits and / . _ + -, and sshd's shell would misread it. Install pocket under a plain path, or set POCKET_BIN to one."
  if [ "$1" = - ]; then keytext=$(cat); else [ -f "$1" ] || key_die "no such file: $1"; keytext=$(cat -- "$1") || key_die "cannot read $1"; fi

  # Exactly one key line, and a key ssh-keygen accepts.
  keytext=${keytext%$'\n'}; keytext=${keytext%$'\r'}
  case $keytext in *$'\n'*|'') key_die "expected exactly one public key line" ;; esac
  case $keytext in ssh-*|ecdsa-*|sk-*) ;; *) key_die "that is not a public key line (it must start with ssh-)" ;; esac
  key_work=""
  tmp=$(mktemp) || key_die "cannot make a temp file"; trap 'rm -f "$tmp" "${key_work:-}"' EXIT     # temp paths are global for the trap
  printf '%s\n' "$keytext" > "$tmp" || key_die "cannot write a temp file"
  info=$(ssh-keygen -lf "$tmp" 2>/dev/null) || key_die "ssh-keygen does not accept that as a public key"
  fp=$(awk '{print $2}' <<<"$info")

  # Read before anything is touched: a refusal changes nothing.
  read -r ktype kblob _ <<<"$keytext"
  if [ -e "$auth" ]; then lines=$(key_lines "$auth" "$ktype" "$kblob" "$bin") || key_die "cannot read $auth"; fi
  open=$(awk '$2 == "open" { printf "%s%s", sep, $1; sep = ", " }' <<<"$lines")
  [ -z "$open" ] || key_die "nothing changed: line $open of $auth already holds this key, and pocket did not write it, so this key may be able to do more than approve. Remove each line named and run key add again."
  # A spelling key_lines does not know: if ssh-keygen finds the key on more lines than it placed, refuse too.
  seen=$(ssh-keygen -lf "$auth" 2>/dev/null | awk -v fp="$fp" '$2 == fp && $NF !~ /-CERT\)$/ { n++ } END { print n + 0 }')
  [ "$seen" -le "$(grep -c . <<<"$lines")" ] || key_die "nothing changed: $auth already holds this key on a line pocket cannot read, so this key may be able to do more than approve. Remove that line and run key add again."

  [ -x "$bin" ] || echo "pocket: key add: note: $bin is not installed yet; run pocket's install.sh" >&2

  if [ -n "$lines" ] && ! awk '$2 == "old" { found=1 } END { exit !found }' <<<"$lines"; then
    echo "already installed: $fp"
    return 0
  fi
  if ! mkdir -p "$(dirname "$auth")" || ! touch "$auth"; then
    key_die "cannot prepare $auth"
  fi
  # mktemp reserves a unique backup name even when two updates happen within the same second.
  backup=$(mktemp "$auth.bak-pocket-$(date +%Y-%m-%d-%H%M%S).XXXXXX") || key_die "cannot back up $auth"
  cp -p "$auth" "$backup" || key_die "cannot back up $auth"
  if [ -n "$lines" ]; then
    key_work=$(mktemp "$auth.new.XXXXXX") || key_die "cannot stage $auth"
    if key_lines "$auth" "$ktype" "$kblob" "$bin" rewrite > "$key_work" &&
      chmod 600 "$key_work" && mv -f "$key_work" "$auth"; then
      echo "updated: $fp (backup of authorized_keys beside it)"
    else
      key_die "cannot replace $auth"
    fi
  else
    chmod 600 "$auth" || key_die "cannot prepare $auth"
    # keytext starts with the key type (checked above), so it carries no options of its own.
    # A file that does not end in a newline would get this line glued onto its last one.
    [ -z "$(tail -c 1 "$auth")" ] || nl=$'\n'
    printf '%srestrict,command="%s --door" %s\n' "$nl" "$bin" "$keytext" >> "$auth" || key_die "cannot write $auth"
    echo "installed: $fp (backup of authorized_keys beside it)"
  fi
}

# ---- shortcut make: write and sign the approval, Attach or Lob Shortcut ----
# ~/.config/pocket/hosts holds "<label> <host> <user>" lines, read with `read`, never sourced; blank and # lines are
# skipped. Exit 2: the hosts file is refused, and nothing is written. Exit 3: no `shortcuts` command (only a Mac has
# one), and the unsigned plist is kept. Exit 1: anything else failed, a sign included; the plist is kept, no .shortcut.
# --reveal runs after everything is written: a failed `open` exits 1 with the files in place; off macOS it exits 0.
shortcut_die() { echo "pocket: shortcut make: $1" >&2; exit "${2:-1}"; }

shortcut_cleanup() {
  trap '' INT TERM HUP
  end_tree() {  # List children before their parent exits and they lose it.
    local kid kids
    kids=$(pgrep -P "$1"); kill "$1" 2>/dev/null
    # shellcheck disable=SC2086 # split pgrep's list of numeric pids
    for kid in $kids; do end_tree "$kid"; done
  }
  if [ -n "$shortcut_pid" ]; then
    kill "$shortcut_pid" 2>/dev/null
    wait "$shortcut_pid" 2>/dev/null
  fi
  [ -z "$notice_timer_pid" ] || end_tree "$notice_timer_pid"
  [ -z "$notice_sender_pid" ] || end_tree "$notice_sender_pid"
  rm -rf "$shortcut_work"
}

# The private FIFO is open at both ends before the child starts. Only the ready line travels through it.
shortcut_serve() {
  local address=$1 resolved=$2 source=$3 name=$4 line='' host=$1 i rc
  local ready_re='^ready (http://(\[[0-9a-fA-F:]+\]|[a-zA-Z0-9._-]+):[1-9][0-9]{0,4}/[0-9a-f]{32}/[a-zA-Z0-9_%.-]+\.shortcut)$'
  case $host in *:*) host="[$host]" ;; esac
  mkfifo "$shortcut_work/ready" || return 1
  exec 8<> "$shortcut_work/ready" || return 1
  python3 -I "$lib/send.py" --serve "$address" "$resolved" "$source" "$name" "$$" "$SEND_LIMIT" \
    </dev/null >"$shortcut_work/ready" 8>&- &
  shortcut_pid=$!
  for ((i=0; i<20; i++)); do
    IFS= read -r -t 1 line <&8 && break
    kill -0 "$shortcut_pid" 2>/dev/null || break
  done
  exec 8>&-
  if [[ $line =~ $ready_re ]] && [[ ${BASH_REMATCH[1]} == "http://$host:"*"/${name// /%20}.shortcut" ]]; then
    shortcut_link=${BASH_REMATCH[1]}
    return 0
  fi
  kill "$shortcut_pid" 2>/dev/null
  wait "$shortcut_pid" 2>/dev/null; rc=$?
  shortcut_pid=
  [ "$rc" -ne 2 ] || return 2
  return 1
}

shortcut_notice() {  # name, link, instructions; the sender may echo the URL or its token back on stderr
  local name=$1 link=$2 token err=$shortcut_work/notice.err rc line title
  if [ "$cfg_notify" = none ]; then
    echo "pocket: notify=none, nothing sent" >&2
    return
  fi
  flush_unread
  title=$(printf 'Download %s' "$name")
  send_notice "$err" "$title" "$3" "$link" "Download shortcut"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    token=${link%/*}; token=${token##*/}
    echo "pocket: notification failed (exit $rc), nothing sent: $(
      while IFS= read -r line || [ -n "$line" ]; do
        line=${line//"$link"/[link]}
        printf '%s\n' "${line//"$token"/[token]}"
      done < "$err" | redact | head -c 200 | tr -d '[:cntrl:]' | clean_text cut
    )" >&2
  elif [ "$cfg_notify" = pushover ] && grep -q -x -F "pocket: push: $PUSH_OFF" "$err"; then
    echo "pocket: $PUSH_OFF" >&2
  fi
  rm -f "$err"
}

shortcut_delivery() {  # name, resolved addresses, readiness result
  local rc=$3
  local instructions="Open the link and tap Add Shortcut. If your phone downloads the file instead, open it from Files."
  case $rc in
    2) shortcut_die "send_address refused after signing. Nothing served." 2 ;;
    0) ;;
    *) shortcut_die "the download server did not start. Nothing served." ;;
  esac
  case $2 in 127.*|::1|::1,*) echo "pocket: loopback works only on this computer. The phone cannot open this link." >&2 ;; esac
  printf '%s\n' "$shortcut_link"
  echo "$instructions"
  echo "Waiting for one download or 15 minutes, whichever comes first."
  shortcut_notice "$1" "$shortcut_link" "$instructions"
  wait "$shortcut_pid"; rc=$?
  shortcut_pid=
  case $rc in
    0) echo "Shortcut downloaded." ;;
    4) shortcut_die "time ran out before a download" ;;
    *) shortcut_die "the download server stopped unexpectedly" ;;
  esac
}

verb_shortcut_make() {     # [attach|lob] [--reveal|--send]
  local kind=approval name=$cfg_shortcut_name option url lower menu_line resolved ready_rc=0
  # APFS ignores case, so shortcut_name=attach or lob, in any case, is the same file as that shortcut: every make refuses it
  lower=$(printf '%s' "$cfg_shortcut_name" | tr '[:upper:]' '[:lower:]')
  case $lower in
    attach) shortcut_die "shortcut_name $cfg_shortcut_name is the Attach shortcut's file; choose another shortcut_name first" 2 ;;
    lob) shortcut_die "shortcut_name $cfg_shortcut_name is the Lob shortcut's file; choose another shortcut_name first" 2 ;;
  esac
  case ${1:-} in
    attach) kind=attach; name=Attach; shift ;;
    lob) kind=lob; name=Lob; shift ;;
  esac
  option=${1:-}
  if [ "$option" = --send ]; then
    set +a +x +v
    # shellcheck disable=SC2154 # cfg_ names are set by lib/config.sh
    [ -n "$cfg_send_address" ] || shortcut_die "set send_address to this computer's private address first" 2
    resolved=$(python3 -I "$lib/send.py" --check "$cfg_send_address") || exit $?
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
  fi
  local hosts=$HOME/.config/pocket/hosts line n=0 labels=" " rc dir plist signed icon
  local -a fields triples
  triples=()
  if [ "$kind" != attach ]; then
    _pocket_file_ok "$hosts"; rc=$?     # the same ownership and mode check as the config and deny files
    [ $rc -ne 1 ] || shortcut_die "$hosts is missing: it names each computer, one '<label> <host> <user>' line each" 2
    [ $rc -eq 0 ] || exit 2
    while IFS= read -r line || [ -n "$line" ]; do
      n=$((n + 1))
      read -ra fields <<< "${line%$'\r'}"
      case ${fields[0]:-} in ''|'#'*) continue ;; esac
      [ ${#fields[@]} -eq 3 ] || shortcut_die "$hosts line $n: want '<label> <host> <user>', three words" 2
      case ${fields[*]} in *[[:cntrl:]]*) shortcut_die "$hosts line $n: a control character" 2 ;; esac
      case $labels in *" ${fields[0]} "*) shortcut_die "$hosts line $n: repeated label '${fields[0]}'" 2 ;; esac
      labels="$labels${fields[0]} "
      triples+=("${fields[@]}")
    done < "$hosts"
    [ ${#triples[@]} -gt 0 ] || shortcut_die "$hosts names no host" 2
  fi

  dir=$STATE_DIR/shortcut
  plist=$dir/$name.plist
  signed=$dir/$name.shortcut
  mkdir -p "$dir" || shortcut_die "cannot make $dir"
  shortcut_work=$(mktemp -d "$dir/new.XXXXXX") || shortcut_die "cannot write in $dir"
  shortcut_pid='' notice_sender_pid='' notice_timer_pid=''  # for the EXIT trap
  trap shortcut_cleanup EXIT
  if [ "$kind" = attach ]; then
    # shellcheck disable=SC2154 # cfg_ names are set by lib/config.sh
    python3 -I "$lib/shortcut.py" --attach "$shortcut_work/plist" "$cfg_attach_command" "$cfg_attach_app" || shortcut_die "could not write $plist"
  elif [ "$kind" = lob ]; then
    python3 -I "$lib/shortcut.py" --lob "$shortcut_work/plist" "${triples[@]}" || shortcut_die "could not write $plist"
  else
    # shellcheck disable=SC2154 # cfg_ names are set by lib/config.sh
    python3 -I "$lib/shortcut.py" "$shortcut_work/plist" --handoff-app "$cfg_handoff_app" --read-before-go "$cfg_read_before_go" "${triples[@]}" || shortcut_die "could not write $plist"
    if [ "$cfg_read_before_go" = on ]; then
      menu_line='First menu: Full command, Skip. Set read_before_go=off and remake the shortcut to show Go first.'
    else
      menu_line='First menu: Go, Skip, Full command. Set read_before_go=on and remake the shortcut to show Full command first.'
    fi
  fi
  # Take the signing input from this run's own plist before publishing it.
  cat -- "$shortcut_work/plist" > "$shortcut_work/.input.shortcut" || shortcut_die "could not prepare $plist"
  mv -f "$shortcut_work/plist" "$plist" || shortcut_die "could not write $plist"
  rm -f "$signed" || shortcut_die "cannot remove the old $signed"     # an old one must not pass for this one
  icon=$dir/Pocket-icon.png     # for Add to Home Screen; written before signing, so it is there even where signing cannot be done
  cat -- "$lib/../assets/shortcut-icon.png" > "$shortcut_work/icon" && mv -f "$shortcut_work/icon" "$icon" ||
    shortcut_die "could not copy $lib/../assets/shortcut-icon.png to $icon: run ./install.sh again"
  if ! command -v shortcuts >/dev/null 2>&1; then
    [ "$kind" != approval ] || echo "$menu_line"
    shortcut_die "signing needs a Mac (there is no shortcuts command here). The unsigned file is $plist" 3
  fi
  # `shortcuts sign` reads only a file whose name ends in .shortcut ("isn't in the correct format" for a .plist)
  shortcuts sign --mode people-who-know-me --input "$shortcut_work/.input.shortcut" --output "$shortcut_work/$name.shortcut" < /dev/null &&
    [ -f "$shortcut_work/$name.shortcut" ] || shortcut_die "signing failed. The unsigned file is $plist"
  if [ "$option" = --send ]; then
    shortcut_serve "$cfg_send_address" "$resolved" "$shortcut_work/$name.shortcut" "$name"; ready_rc=$?
  fi
  mv -f "$shortcut_work/$name.shortcut" "$signed" || shortcut_die "cannot publish $signed"
  echo "wrote $dir"
  if [ "$kind" = attach ]; then
    url=$(python3 -I -c 'import pathlib, sys; print(pathlib.Path(sys.argv[1]).absolute().as_uri())' "$signed") || shortcut_die "could not make the import link"
    echo "import on this Mac: $url"
  elif [ "$kind" = approval ]; then
    echo "$menu_line"
  fi
  echo "AirDrop $signed to your iPhone or iPad, then follow docs/phone.md"
  echo "For a Home Screen icon, AirDrop $icon too (docs/phone.md 'A Home Screen icon')"
  # the folder alone, as a file URL a terminal opens in Finder; a relative state_dir is made absolute for it
  url=$dir/
  [[ $url == /* ]] || url=$PWD/$url
  url=$(python3 -I -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$url") || shortcut_die "could not make the folder's URL"
  echo "open in Finder: file://$url"
  if [ "$option" = --send ]; then
    shortcut_delivery "$name" "$resolved" "$ready_rc"
    return
  fi
  [ "$option" = --reveal ] || return 0
  if [ "$(uname -s)" = Darwin ]; then
    open -R "$signed" < /dev/null || shortcut_die "could not show $signed in Finder"
  else
    echo "pocket: shortcut make: --reveal works on macOS only"
  fi
}

