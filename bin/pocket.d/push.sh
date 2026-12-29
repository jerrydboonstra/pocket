# Secrets stay out of the queue and out of stored output.
SECRET_RE='xox[abp]-|ops_|ghp_|gh[ousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22}|glpat-[A-Za-z0-9_-]{20}|AKIA[0-9A-Z]{16}|-----BEGIN'
# A long run of base64 characters is a secret too, unless it is a path: it starts with / (a ~ before it is outside the run)
# and every segment is under 40 characters and holds no + or =. A leading NAME= (under 40 characters, as in VAR=/path or
# --dir=/path) is dropped first. Only the check skips paths; redact() masks every long run.
# debt: a base64 blob that starts with / and happens to hold no + or = and no 40-character segment passes as a path
LONG_RE='[A-Za-z0-9+/=]{40,}'
PATH_RUN_RE='^([A-Za-z0-9]{1,39}=)?(/[A-Za-z0-9]{0,39})+$'
# A release line carries TIP=<40 lowercase hex> (a commit sha, not a secret); the sha ends at a space, a quote or the end of the line.
# Every other long token is still a secret. tip_split cuts the sha in two so the long-token rule skips it, tip_join puts it back.
TIP_SHA='(^|[^A-Za-z0-9+/=])TIP=([0-9a-f]{20})([0-9a-f]{20})([ "'"'"']|$)'
TIP_MARK=$'\001'   # a byte no stored text holds: the text check refuses control bytes
tip_split() { sed -E "s/$TIP_SHA/\\1TIP=\\2${TIP_MARK}\\3\\4/g"; }
tip_join() { sed -E "s/TIP=([0-9a-f]{20})${TIP_MARK}([0-9a-f]{20})/TIP=\\1\\2/g"; }
redact() {
  tip_split | sed -E -e 's/xox[abp]-[A-Za-z0-9-]*/[redacted]/g' -e 's/ops_[A-Za-z0-9._-]*/[redacted]/g' \
         -e 's/ghp_[A-Za-z0-9]*/[redacted]/g' -e 's/gh[ousr]_[A-Za-z0-9]{36,}/[redacted]/g' -e 's/github_pat_[A-Za-z0-9_]{22,}/[redacted]/g' \
         -e 's/glpat-[A-Za-z0-9_-]{20,}/[redacted]/g' -e 's/AKIA[0-9A-Z]{16}/[redacted]/g' \
         -e 's/-----BEGIN.*/[redacted]/g' -e 's/[A-Za-z0-9+/=]{40,}/[redacted]/g' | tip_join
}

# whether standard input looks like it holds a secret; the one check for the command, --why, --does and --label
holds_secret() {
  local text
  text=$(tip_split)
  grep -E -q -e "$SECRET_RE" <<< "$text" && return 0
  grep -E -o -e "$LONG_RE" <<< "$text" | grep -E -q -v -e "$PATH_RUN_RE"
}

# char_cut <text> <max>: CHARS is the text's length in characters (UTF-8 code points) and CUT the byte at which character
# max+1 starts, -1 when there is none. With LC_ALL=C ${#t} counts bytes, so a byte that isn't a continuation byte
# (10xxxxxx) starts a character.
char_cut() {
  local text=$1 max=$2 i=0 len=${#1} b
  CHARS=0 CUT=-1
  while [ "$i" -lt "$len" ]; do
    b=${text:i:1}
    case $b in [$'\x80'-$'\xbf']) ;; *) CHARS=$((CHARS + 1)); [ "$CHARS" -eq $((max + 1)) ] && CUT=$i ;; esac
    i=$((i + 1))
  done
}

# the text cut at a word boundary to at most TITLE_WHY characters, with … when anything was left off
title_cut() {
  local text=$1 head
  char_cut "$text" "$TITLE_WHY"
  if [ "$CUT" -lt 0 ]; then printf '%s' "$text"; return; fi
  head=${text:0:CUT}
  [ "${text:CUT:1}" = ' ' ] || [[ $head != *' '* ]] || head=${head% *}
  head=${head%"${head##*[! ]}"}                     # no space before the …
  printf '%s…' "${head:-${text:0:CUT}}"
}

# the first line of a notification, card or show: headline <label> <mark> <why>
headline() {
  local mark=''
  case $2 in release) mark='🚀 ' ;; spend) mark='💸 ' ;; esac
  printf '%s%s%s' "$mark" "${1:+$1 → }" "$3"
}

# an entry's first lines on the card and show: its headline, then its --does line when it has one
entry_lead() {
  local does
  printf '%s\n' "$(headline "$(meta_get "$1" label)" "$(meta_get "$1" mark)" "$(meta_get "$1" why)")"
  does=$(meta_get "$1" does)
  [ -z "$does" ] || printf '%s\n' "$does"
}

# A field as html text. sed, not ${x//&/...}: bash 5.2 reads & in a replacement as the matched text, older bash does not.
html_escape() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

# ---- push: one Pushover message. The two keys are read from the user's key commands and reach curl only as a config on
# its standard input: never an argument, an exported variable, a file (so a key is never fed through a here-string, which
# bash may write to disk), a log or a line of output ----
PUSH_URL=https://api.pushover.net/1/messages.json
PUSH_OFF='push_backend=none, nothing sent'
PUSH_SCHEMES='http|https|shortcuts'     # what the URL slot takes; also the links left out of the message's secret check
PUSH_USAGE='usage: pocket push TITLE MESSAGE [-1|0|1] [URL] [URL_TITLE] [html]'

push_usage() { printf 'pocket: push: %s\n%s\n' "$1" "$PUSH_USAGE" >&2; exit 2; }
push_die() { echo "pocket: push: $1" >&2; exit 1; }

# A message as the secret check reads it: without its links (a long path is not a secret) and without the b, i and u tags
# (so a TIP=<hash> inside bold still ends where the check expects, and a secret split by one is seen whole).
# debt: a secret written as part of a link is not seen; the rest of the text is
push_checked_text() { sed -E -e "s#($PUSH_SCHEMES)://[^[:space:]\"'<>]*# #g" -e 's#</?[biu]>##g'; }

# An html message may link only to http and https: a shortcuts:// anchor would reach an Attach link around
# push_check_attach, which checks the URL slot alone. Every href in a tag must read href="http(s)://..." (or in single
# quotes), and "shortcuts:" may not appear at all, as an app can make bare text a link. Nothing is decoded: a character
# reference is one more form that isn't that one. Parsers disagree on malformed tags (a quote inside an unquoted value or a
# name), so a tag's end is trusted only when the whole tag is well formed; otherwise everything after its < is checked.
push_check_html() {  # message; 1 when it holds another link
  local LC_ALL=C rest seg
  local s=$' \t\r\n\f'
  local value='"[^"]*"|'"'"'[^'"'"']*'"'"'|[^]"'"'"'<>=`'"$s"']+'
  local tag="^[a-z][a-z0-9-]*([$s/]+[a-z_:][a-z0-9_.:-]*([$s]*=[$s]*($value))?)*[$s/]*>"
  local eq='^[[:space:]]*='
  local good='^=("https?://[^"'"'"'<>[:space:]]*"|'"'"'https?://[^"'"'"'<>[:space:]]*'"'"')'
  rest=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  case $rest in *shortcuts:*) return 1 ;; esac
  while [[ $rest == *'<'* ]]; do
    rest=${rest#*<}                 # every < is tried, a quoted one too
    [[ $rest == [a-z]* ]] || continue                   # only a letter opens a tag that can carry a link
    seg=$rest
    ! [[ $rest =~ $tag ]] || seg=${BASH_REMATCH[0]}
    while [[ $seg == *href* ]]; do
      seg=${seg#*href}
      ! [[ $seg =~ $eq ]] || [[ $seg =~ $good ]] || return 1
    done
  done
}

push_check_secret() {  # field name; reads its text on stdin
  if holds_secret; then echo "pocket: push: $1 looks like it holds a secret" >&2; exit 2; fi
}

# push_key <setting>: runs that key command and leaves the key in PUSH_KEY. Its output and stderr are never shown.
push_key() {
  local setting=$1 name=cfg_$1 rc
  local +x out=
  local -a argv
  read -ra argv <<< "${!name}"        # the command's words, split on blanks; this holds no key
  [ ${#argv[@]} -gt 0 ] || push_die "$setting is not set"
  { [ -f "${argv[0]}" ] && [ -x "${argv[0]}" ]; } || push_die "$setting: command not found or not executable"
  out=$("${argv[@]}" < /dev/null 2> /dev/null; rc=$?; printf x; exit $rc); rc=$?
  [ $rc -eq 0 ] || push_die "$setting: the command exited $rc"
  out=${out%x}; out=${out%$'\n'}; out=${out%$'\r'}
  [ -n "$out" ] || push_die "$setting: the command printed nothing"
  case $out in
    *$'\n'*) push_die "$setting: the command printed more than one line" ;;
    *[[:cntrl:]]*) push_die "$setting: the command printed a control character" ;;
  esac
  PUSH_KEY=$out
}

# one line of curl's config: a form field taken literally (no @ or < file, no ;type=). In a quoted config value curl reads
# \\ \" \r and \n.
push_field() {  # name value
  local +x word=
  word=$(printf '%s\n' "$2" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e "s/$(printf '\r')/\\\\r/g" |
    awk 'NR > 1 { printf "\\n" } { printf "%s", $0 }')
  printf 'form-string = "%s=%s"\n' "$1" "$word"
}

# push_pct_decode <text>: prints it percent-decoded once. Fails on a bad or cut-off escape and on %00 (which bash
# cannot hold). The \x comes from a variable: a backslash written in ${//} is read differently by bash 3.2 and 5.
push_pct_decode() {
  local LC_ALL=C s=$1 bs='\x' out
  case $s in *%*) ;; *) printf '%s' "$s"; return 0 ;; esac
  [[ $s =~ %([^0-9A-Fa-f]|.[^0-9A-Fa-f]|.?$) ]] && return 1
  case $s in *%00*) return 1 ;; esac
  out=$(printf '%b' "${s//%/$bs}"; printf x) || return 1
  printf '%s' "${out%x}"
}

# An Attach tap link (shortcuts://run-shortcut?name=Attach&input=text&text=T) puts T after the attach command on the
# clipboard, so every T, percent-decoded once, may hold only a session name's characters. Any shortcuts:// link counts,
# whatever its path (run-shortcut, x-callback-url/run-shortcut, run-shortcut/), and the query ends at a # as a URL
# parser ends it. Each key and value is decoded before it is read (t%65xt= is text=, %41ttach is Attach), the name in
# any case, and every name= and text= counts, so a second text= or name= cannot hide a first. Fails on a bad Attach
# link; other links pass.
push_check_attach() {  # url
  local LC_ALL=C url=$1 lower q part key val attach='' bad=''
  local -a parts texts
  lower=$(printf '%s' "$url" | tr '[:upper:]' '[:lower:]')
  case $lower in shortcuts://*\?*) ;; *) return 0 ;; esac
  q=${url#*\?}; q=${q%%#*}
  texts=()
  IFS='&' read -ra parts <<< "$q"       # read, not $q unquoted: a * in the link must not glob
  for part in ${parts[@]+"${parts[@]}"}; do
    key=$(push_pct_decode "${part%%=*}") || { bad=1; continue; }
    case $part in *=*) val=${part#*=} ;; *) val='' ;; esac
    key=$(printf '%s' "$key" | tr '[:upper:]' '[:lower:]')
    case $key in
      name) val=$(push_pct_decode "$val") || { bad=1; continue; }
            [ "$(printf '%s' "$val" | tr '[:upper:]' '[:lower:]')" != attach ] || attach=1 ;;
      text) texts+=("$val") ;;
    esac
  done
  [ -n "$attach" ] || return 0
  [ -z "$bad" ] || return 1
  for val in ${texts[@]+"${texts[@]}"}; do
    case $val in *[!A-Za-z0-9._:%-]*) return 1 ;; esac
    val=$(push_pct_decode "$val") || return 1
    case $val in *[!A-Za-z0-9._:-]*) return 1 ;; esac
  done
  return 0
}

verb_push() {
  set +a +x +v                        # a caller's SHELLOPTS must not export or trace a key
  [ $# -ge 2 ] && [ $# -le 6 ] || push_usage "takes 2 to 6 arguments"
  local title=$1 message=$2 priority=${3:-0} url=${4:-} url_title=${5:-} html=${6:-} rc code
  [ -n "$title" ] && [ -n "$message" ] || push_usage "TITLE and MESSAGE are needed"
  case $priority in -1|0|1) ;; *) push_usage "PRIORITY must be -1, 0 or 1" ;; esac
  case $url in *[[:cntrl:]]*) push_usage "URL has a control character" ;; esac
  [ -z "$url" ] || [[ $url =~ ^($PUSH_SCHEMES)://. ]] || push_usage "URL must start with http://, https:// or shortcuts://"
  push_check_attach "$url" || push_usage "an Attach link's text may hold only A-Z a-z 0-9 . _ : -"
  [ -z "$url_title" ] || [ -n "$url" ] || push_usage "URL_TITLE needs a URL"
  case $html in ''|html) ;; *) push_usage "the sixth argument is html or empty" ;; esac
  [ -z "$html" ] || push_check_html "$message" ||
    push_usage "a link in an html message must start with http:// or https://; give a shortcuts:// link as the URL"
  printf '%s' "$title" | push_check_secret TITLE || exit
  printf '%s' "$message" | push_checked_text | push_check_secret MESSAGE || exit
  printf '%s' "$url_title" | push_check_secret URL_TITLE || exit
  # shellcheck disable=SC2154 # cfg_ names are set by lib/config.sh
  if [ "$cfg_push_backend" = none ]; then echo "pocket: push: $PUSH_OFF" >&2; return 0; fi

  unset PUSH_KEY                      # a value from the environment would stay exported
  local +x user='' token='' config='' reply=''
  push_key push_user_key_command; user=$PUSH_KEY
  push_key push_app_token_command; token=$PUSH_KEY
  unset PUSH_KEY
  config=$(
    push_field token "$token"
    push_field user "$user"
    push_field title "$title"
    push_field message "$message"
    push_field priority "$priority"
    [ -z "$url" ] || push_field url "$url"
    [ -z "$url_title" ] || push_field url_title "$url_title"
    [ -z "$html" ] || push_field html 1
  )
  # -q first: no .curlrc, which could trace the request. The last line of what comes back is the HTTP code.
  reply=$(printf '%s\n' "$config" | curl -q -sS --max-time 15 -o /dev/null -w '\n%{http_code}' -K - "$PUSH_URL" 2>&1); rc=$?
  if [ $rc -ne 0 ]; then
    reply=${reply%$'\n'*}
    while [[ $reply == *$'\n' ]]; do reply=${reply%$'\n'}; done
    reply=${reply//"$token"/[redacted]}
    reply=${reply//"$user"/[redacted]}
    push_die "$(printf '%s' "$reply" | redact | tr '\n' ' ' | tr -d '[:cntrl:]')"
  fi
  code=${reply##*$'\n'}
  [ "$code" = 200 ] || push_die "Pushover returned HTTP $(printf '%s' "$code" | tr -cd '0-9')"
}

NOTICE_NL=$'\037'   # a newline in a message on its way to the notify host: no field can hold it (ask refuses control bytes)

# send_notice <errfile> <title> <message> <url> <url title>: one notification by the configured path, abandoned after
# NOTIFY_LIMIT seconds. Returns the sender's exit status. The caller checks that notify is not none.
send_notice() {
  local err=$1 title=$2 message=$3 link=$4 link_title=$5 pid watchdog rc here=''
  if [ "$cfg_notify" = pushover ] && [ -z "$cfg_notify_host" ]; then
    here=yes
    message=${message//"$NOTICE_NL"/$'\n'}
    # a stopped run sends from inside the ssh door: without this the push would be read as a call from the device
    ( unset SSH_ORIGINAL_COMMAND SSH_CONNECTION; exec "$BASH" -p "$0" push "$title" "$message" 0 "$link" "$link_title" html ) > /dev/null 2> "$err" &
  else
    printf '%s\n' "$title" "$message" 0 "$link" "$link_title" |
      "$NOTIFY_SSH" -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 \
        "$cfg_notify_host" "$NOTIFY_REMOTE" > /dev/null 2> "$err" &
  fi
  pid=$!
  notice_sender_pid=$pid
  # a local push has children of its own (curl, a key command): they are ended with it
  # debt: only direct children are ended: curl (capped at 15 s) or a key command a level further down can outlive the limit
  ( sleep "$NOTIFY_LIMIT"; [ -z "$here" ] || pkill -P "$pid" 2>/dev/null; kill "$pid" 2>/dev/null ) > /dev/null 2>&1 &
  watchdog=$!
  notice_timer_pid=$watchdog
  disown "$watchdog" 2>/dev/null
  { wait "$pid"; rc=$?; } 2>/dev/null
  notice_sender_pid=
  pkill -P "$watchdog" 2>/dev/null; kill "$watchdog" 2>/dev/null
  notice_timer_pid=
  return "$rc"
}

# Reads stdin and writes it fit to show: no control byte but newline and tab, no C1 control (U+0080-009F), no mark that
# changes the reading direction (U+061C, U+200E, U+200F, U+202A-202E, U+2066-2069) and no line or paragraph separator
# (U+2028, U+2029). Everything else stays, wide and no-break spaces, joiners and soft hyphens included: this text is read,
# not run, so a blank that only looks like a blank does no harm. With "cut", for text clipped at a byte count, a last
# character that was cut in half goes too. Taking one sequence out can join its neighbours into another, hence the loop.
clean_text() {  # [cut]
  local LC_ALL=C s
  flush_unread
  # the x keeps the end of the text as it is: seds differ on a last line with no newline, and $(...) drops newlines
  s=$({ LC_ALL=C tr -d '\000-\010\013-\037\177'; echo x; } | LC_ALL=C sed -e :a -e $'s/\xc2[\x80-\x9f]//g' \
    -e $'s/\xd8\x9c//g' -e $'s/\xe2\x80[\x8e\x8f\xa8-\xae]//g' -e $'s/\xe2\x81[\xa6-\xa9]//g' -e ta)
  s=${s%x}
  while [ "${1:-}" = cut ]; do
    case $s in
      *[$'\xc2'-$'\xf4']) s=${s%?} ;;
      *[$'\xe0'-$'\xf4'][$'\x80'-$'\xbf']) s=${s%??} ;;
      *[$'\xf0'-$'\xf4'][$'\x80'-$'\xbf'][$'\x80'-$'\xbf']) s=${s%???} ;;
      *) break ;;
    esac
  done
  printf '%s' "$s"
}

# A run stopped at the limit sends one push, the entry's title and the line, with no link. It never changes the run's
# outcome, and the entry's own push record (what became of the ask's notification) stays.
notify_stopped() {  # id
  local err rc title
  [ "$cfg_notify" = none ] && return 0
  err=$(mktemp "$RUN_DIR/tmp.XXXXXX") || return 0
  title=$(headline "$(meta_get "$1" label)" "$(meta_get "$1" mark)" "$(title_cut "$(meta_get "$1" why | redact)")")   # redact before the cut
  send_notice "$err" "$title" "$(html_escape "$(stopped_note "$1")")" '' ''; rc=$?
  [ "$rc" -eq 0 ] || echo "pocket: $1 was stopped, but the notification was not sent (exit $rc): $(redact < "$err" | head -c 200 | tr -d '[:cntrl:]' | clean_text cut)" >&2
  rm -f "$err"
  return 0
}

# "shortcuts:" in a field of our own push is broken up, since push refuses that text in html (push_check_html)
break_links() { sed -E 's/([Ss][Hh][Oo][Rr][Tt][Cc][Uu][Tt][Ss]):/\1 :/g'; }

notify_phone() {  # id who item why label does mark; never fails the ask: the entry is already queued
  local id=$1 who=$2 item=$3 why=$4 label=$5 does=$6 mark=$7 err rc title message link needs nl=$NOTICE_NL
  [ "$cfg_notify" = none ] && return 0
  flush_unread   # before the first $(...): the title and the message are built from them
  err=$(mktemp "$RUN_DIR/tmp.XXXXXX") || return 0
  # the title says what this ask does, so two asks on one item never read alike; --why goes under it when --does leads
  title=$(headline "$label" "$mark" "$(title_cut "$(what_line "$does" "$why" | redact)")")   # redact before the cut
  needs=''; if is_handoff "$id"; then needs=$HANDOFF_NEEDS$nl; fi
  message="$(buttons_of "$id")$nl$needs$(html_escape "$who" | break_links) · $(html_escape "$item") · $(date +%H:%M)"
  # why is redacted, as the title is
  [ -z "$does" ] || message="<b>$(html_escape "$(printf '%s' "$why" | redact)" | break_links)</b>$nl$message"
  # shellcheck disable=SC2154 # cfg_ names are set by lib/config.sh
  link="shortcuts://run-shortcut?name=${cfg_shortcut_name// /%20}&input=text&text=$id"
  send_notice "$err" "$title" "$message" "$link" "Open in $cfg_shortcut_name"; rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "pocket: entry $id is queued, but the notification was not sent (exit $rc): $(redact < "$err" | head -c 200 | tr -d '[:cntrl:]' | clean_text cut)" >&2
  fi
  if [ "$cfg_notify" = pushover ] && [ "$rc" -eq 0 ] && grep -q -x -F "pocket: push: $PUSH_OFF" "$err"; then
    # push_backend=none where the push ran: it ended well and sent nothing
    echo "pocket: entry $id is queued, but the notification was not sent (push_backend=none)" >&2
    record_push "$id" "$rc" "$err" off
  else
    record_push "$id" "$rc" "$err"
  fi
  rm -f "$err"
  return 0
}

# bash 3.2 (macOS /bin/bash) keeps what it could not write to a reader that has gone, and puts it in its next output: a
# file, a $(...), the push. Call this before output that is kept, to let it out to /dev/null; printf '' would not.
flush_unread() { echo > /dev/null; }
# The push outcome, kept per entry in <id>.push and shown by `pocket result`: "push: sent" or
# "push: NOT sent (exit N: the notify command's last stderr line, redacted)". Never fails the ask.
record_push() {  # id rc errfile [off: it ended well and sent nothing]
  local id=$1 rc=$2 err=$3 last
  flush_unread
  if [ "${4:-}" = off ]; then
    echo "push: NOT sent (push_backend=none)" > "$RUN_DIR/$id.push" 2>/dev/null
  elif [ "$rc" -eq 0 ]; then
    echo "push: sent" > "$RUN_DIR/$id.push" 2>/dev/null
  else
    last=$(grep -v '^[[:space:]]*$' "$err" | tail -n 1 | redact | head -c 200 | tr -d '[:cntrl:]' | clean_text cut)   # redact before the cut
    echo "push: NOT sent (exit $rc${last:+: $last})" > "$RUN_DIR/$id.push" 2>/dev/null
  fi
  return 0
}

