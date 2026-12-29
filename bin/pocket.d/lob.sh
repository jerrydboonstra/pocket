# ---- lob: text from the phone, stored on this computer ----
# `lob txt` over the door stores the text on standard input as one file, $STATE_DIR/lobs/<8 hex>.txt, and answers `lob <id>`.
# Off until the config key lob is on. Pocket never runs a lob and opens none by itself; `pocket lob show` prints one, cleaned, from a shell.
# `pocket lob show|list|clear` are the shell's own verbs (they work with the key on or off); each arriving text removes old lobs first (lob_cleanup). Every refusal removes the temporary file first:
# tap_log_now clears the EXIT trap, so no trap would do it.
LOB_MAX=65536     # bytes a text may hold
LOB_KEEP=200      # texts kept; a few arriving together may pass it, there is no lock
LOB_WAIT=30       # seconds the text has to arrive
lob_tmp='' lob_pid=''
# A signal while the text is arriving: stop the reader, then refuse like any other refusal (removes the temporary file, logs `refused`).
lob_abort() {
  [ -z "$lob_pid" ] || kill "$lob_pid" 2>/dev/null
  lob_refuse "lob: stopped by a signal before the text was stored"
}
lob_refuse() {  # one line for the phone
  [ -z "$lob_tmp" ] || rm -f -- "$lob_tmp"
  refuse_tap "$1"
}
# What counts as a lob: a plain file, not a link, in the lobs folder, named 8 lowercase hex characters and .txt.
lob_file() { local n=${1##*/}; plain_file "$1" && [[ $n =~ ^[0-9a-f]{8}\.txt$ ]]; }
# The folder is checked only by the lob verbs, after the tap log is armed, so a bad one stops no other verb.
lob_dir_check() {
  local d=$STATE_DIR/lobs
  [ ! -L "$d" ] || lob_refuse "lob: the lobs folder is a link"
  if [ -e "$d" ]; then
    [ -d "$d" ] || lob_refuse "lob: the lobs folder is not a folder"
    test -O "$d" || lob_refuse "lob: the lobs folder is not yours"
  else
    mkdir -p "$d" 2>/dev/null || lob_refuse "lob: cannot make the lobs folder"
  fi
  chmod 700 "$d" 2>/dev/null || lob_refuse "lob: cannot set the lobs folder to mode 700"
}
verb_lob() {
  local d=$STATE_DIR/lobs f n size pid start tries=0 id
  # shellcheck disable=SC2154 # set by lib/config.sh
  [ "$cfg_lob" = on ] || lob_refuse "lob is off on this computer: set lob=on in Pocket's config"
  lob_dir_check
  lob_tmp=$(mktemp "$d/.new-XXXXXXXX" 2>/dev/null) || { lob_tmp=''; lob_refuse "lob: cannot make a temporary file"; }
  # At most one byte past the limit is read, in the background, so the wait can end at 30 seconds by the clock.
  trap lob_abort HUP INT TERM
  head -c $((LOB_MAX + 1)) <&0 > "$lob_tmp" 2>/dev/null &
  pid=$! lob_pid=$!
  start=$SECONDS
  while kill -0 "$pid" 2>/dev/null; do
    if [ $((SECONDS - start)) -ge "$LOB_WAIT" ]; then
      { kill "$pid"; wait "$pid"; } 2>/dev/null
      lob_refuse "lob: the text did not all arrive in $LOB_WAIT seconds"
    fi
    sleep 0.1
  done
  lob_pid=
  wait "$pid" 2>/dev/null || lob_refuse "lob: the text could not be read all the way"   # a full disk ends head early
  size=$(wc -c < "$lob_tmp" | tr -d ' ')
  [ "$size" -gt 0 ] || lob_refuse "lob: the text is empty"
  [ "$size" -le "$LOB_MAX" ] || lob_refuse "lob: the text is over $LOB_MAX bytes"
  # bash drops NUL bytes when it reads text, so this looks at the raw bytes
  [ "$(LC_ALL=C tr -d '\000' < "$lob_tmp" | wc -c | tr -d ' ')" -eq "$size" ] || lob_refuse "lob: the text holds a NUL byte"
  command -v iconv > /dev/null 2>&1 || lob_refuse "lob: iconv is not on this computer, so the text cannot be checked"
  # UTF-16LE, not UTF-8, as the target: iconv to UTF-8 lets through bytes above U+10FFFF
  iconv -f UTF-8 -t UTF-16LE < "$lob_tmp" > /dev/null 2>&1 || lob_refuse "lob: the text is not valid UTF-8"
  lob_cleanup 2>/dev/null || true
  set +f; n=0
  for f in "$d"/[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f].txt; do
    if lob_file "$f"; then n=$((n + 1)); fi
  done
  set -f
  [ "$n" -lt "$LOB_KEEP" ] || lob_refuse "lob: there are $LOB_KEEP texts here already: clear some on this computer with pocket lob clear"
  # From here the text is stored or refused whole: a signal must not land between `link` and the log line, which would store it and log it as not stored.
  trap '' HUP INT TERM
  # `link` never replaces a file (a taken name, a link or a folder of that name makes it fail); a few tries, since where hard links don't work a retry would never end
  id=''
  while [ "$tries" -lt 10 ]; do
    tries=$((tries + 1))
    id=$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')
    [[ $id =~ ^[0-9a-f]{8}$ ]] || { id=''; continue; }
    if link "$lob_tmp" "$d/$id.txt" 2>/dev/null; then break; fi
    id=''
  done
  [ -n "$id" ] || lob_refuse "lob: no free name for the text: try again"
  rm -f -- "$lob_tmp"; lob_tmp=''
  tap_id=$id tap_word=stored
  log_before_answer 0
  echo "lob $id"
  trap - HUP INT TERM
}

# ---- the computer's half: `pocket lob show|list|clear` from a shell, and the cleanup an arriving text runs ----
# A refusal from the shell's own verbs: one line, exit 2. They write no tap-log line.
lob_say() { echo "pocket: $1" >&2; exit 2; }
# The lobs folder, read only and never made here: returns 1 when there is none; a link, a non-folder or another owner's stops with exit 2.
lob_dir_view() {
  local d=$STATE_DIR/lobs
  [ ! -L "$d" ] || lob_say "lob: the lobs folder is a link"
  [ -e "$d" ] || return 1
  [ -d "$d" ] || lob_say "lob: the lobs folder is not a folder"
  test -O "$d" || lob_say "lob: the lobs folder is not yours"
}
lob_id_ok() { [[ $1 =~ ^[0-9a-f]{8}$ ]] || lob_say "lob $2 takes an id: 8 lowercase hex characters"; }
# A time in the tap log's form: GNU date reads @epoch with -d, BSD date reads an epoch with -r.
lob_time() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ; }
# Every lob in the folder, one "<mtime> <id>" line each: the files lob_file says are lobs, and no other.
lob_lines() {
  local d=$STATE_DIR/lobs f e
  set +f
  for f in "$d"/[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f].txt; do
    # a lob that goes while we look is skipped, not listed with a made-up time
    if lob_file "$f" && e=$(mtime_of "$f" 2>/dev/null) && [ -n "$e" ]; then echo "$e ${f##*/}"; fi
  done
  set -f
}
verb_lob_local() {
  local sub=${1-} d=$STATE_DIR/lobs id f e s size failed=0 out line
  case $sub in
    show)
      [ $# -eq 2 ] || lob_say "lob show takes one id"
      id=$2; lob_id_ok "$id" show
      lob_dir_view || lob_say "lob $id isn't there"
      f=$d/$id.txt
      lob_file "$f" || lob_say "lob $id isn't there"
      e=$(mtime_of "$f") || lob_say "lob $id isn't there"
      # everything is read before anything is printed, so a lob that goes part way gives one refusal and no half answer
      size=$({ wc -c < "$f"; } 2>/dev/null | tr -d ' ')
      [ -n "$size" ] || lob_say "lob $id isn't there"
      # held in a variable (a lob is at most 64 KB with no NUL), never in a file: an interrupted show leaves nothing behind; the x keeps the last newlines
      out=$({ clean_text < "$f" && echo x; } 2>/dev/null)
      [ -n "$out" ] || lob_say "lob $id isn't there"
      printf '%s\n%s bytes\n%s\n\n' "$f" "$size" "$(lob_time "$e")"
      printf '%s' "${out%x}"
      ;;
    list)
      [ $# -eq 1 ] || lob_say "lob list takes no arguments"
      out=''
      if lob_dir_view; then
        out=$(lob_lines | sort -k1,1nr -k2,2 | while read -r e line; do s=$({ wc -c < "$d/$line"; } 2>/dev/null | tr -d ' '); [ -z "$s" ] || echo "${line%.txt} $(lob_time "$e") $s"; done)
      fi
      if [ -n "$out" ]; then echo "$out"; else echo "no lobs"; fi
      ;;
    clear)
      [ $# -eq 2 ] || lob_say "lob clear takes an id, or --all"
      if [ "$2" = --all ]; then
        lob_dir_view || exit 0
        while read -r e line; do
          rm -f -- "$d/$line" 2>/dev/null || failed=$((failed + 1))
        done < <(lob_lines)
        [ "$failed" -eq 0 ] || lob_say "lob: could not remove $failed of the lobs"
      else
        id=$2; lob_id_ok "$id" clear
        lob_dir_view || lob_say "lob $id isn't there"
        lob_file "$d/$id.txt" || lob_say "lob $id isn't there"
        rm -f -- "$d/$id.txt" 2>/dev/null
        [ ! -e "$d/$id.txt" ] || lob_say "lob: could not remove $id"
      fi
      ;;
    txt) lob_say "lob txt works only over the phone's ssh door" ;;
    *) lob_say "lob takes: show <id>, list, or clear <id | --all>" ;;
  esac
}
# Run by each arriving text once it has passed its checks, before the count: lobs older than lob_keep_days go, and so do plain `.new-` files
# older than an hour. Nothing else is removed, no link is followed, and a failure of it changes nothing (the caller drops its output).
lob_cleanup() {
  local LC_ALL=C d=$STATE_DIR/lobs
  [ ! -L "$d" ] && [ -d "$d" ] || return 0
  # shellcheck disable=SC2154 # set by lib/config.sh
  find "$d" -maxdepth 1 -type f -name '[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f].txt' -mmin "+$((cfg_lob_keep_days * 1440))" -exec rm -f -- {} + || true
  find "$d" -maxdepth 1 -type f -name '.new-*' -mmin +60 -exec rm -f -- {} + || true
}
