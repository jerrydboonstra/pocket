verb_ask() {
  local item='' who='' why='' label='' does='' mark='' field id n reason old='' kind=ask cwd='' has_cwd='' quoted_cwd when_done='' has_when_done=''
  while [ $# -gt 0 ]; do
    if [ "$1" = --handoff ]; then kind=handoff; shift; continue; fi   # a flag: Go never runs this entry; the phone copies it
    [ $# -ge 2 ] || refuse "ask: $1 needs a value"
    case $1 in
      --item) item=$2 ;; --who) who=$2 ;; --why) why=$2 ;;
      --cwd) cwd=$2; has_cwd=yes ;;
      --when-done) when_done=$2; has_when_done=yes ;;
      --label) [[ $2 =~ $LABEL_RE ]] || refuse_tap "ask: --label must be 1 to 12 letters, digits or '-'"
        label=$2 ;;
      --does) ! hidden_chars "$2" || refuse_tap "ask: --does has an invisible or direction-changing Unicode character"
        { [ -n "$2" ] && [ ${#2} -le 200 ] && [[ $2 != *[[:cntrl:]]* ]]; } ||
          refuse_tap "ask: --does must be one line of 200 characters at most"
        does=$2 ;;
      --mark) [ "$2" = release ] || [ "$2" = spend ] || refuse_tap "ask: --mark must be release or spend"
        mark=$2 ;;
      --replaces) [[ $2 =~ ^[0-9a-f]{8}$ ]] || refuse "ask: --replaces must be an entry id"; old=$2 ;;
      *) refuse "ask: unknown option" ;;
    esac
    shift 2
  done
  if [ -n "$has_cwd" ]; then
    [ "$kind" = handoff ] || refuse "ask: --cwd needs --handoff"
    [[ $cwd = /* ]] || refuse "ask: --cwd must be an absolute path"
    [ ${#cwd} -le "$MAX_TEXT" ] || refuse "ask: --cwd is over $MAX_TEXT bytes"
    [[ $cwd != *[[:cntrl:]]* ]] || refuse "ask: --cwd must be one line without control characters"
  fi
  if [ -n "$has_when_done" ]; then
    [ "$kind" = ask ] || refuse "ask: --when-done does not go with --handoff: pocket never learns how a handoff went"
    reason=$(when_done_problem "$when_done") && refuse "ask: --when-done $reason"
    reason=$(tell_names_problem "$when_done") && refuse_tap "ask: --when-done $reason"
  fi
  [[ $item =~ ^[a-z0-9][a-z0-9-]{0,80}$ ]] || refuse "ask: --item must be a queue item id"
  [[ $who =~ $WHO_RE ]] || refuse "ask: --who must be a session name"
  ! hidden_chars "$why" || refuse "ask: --why has an invisible or direction-changing Unicode character"
  [ -n "$why" ] && [ ${#why} -le 200 ] && [[ $why != *[[:cntrl:]]* ]] || refuse "ask: --why must be one line of 200 characters at most"
  for field in why does; do
    ! printf '%s' "${!field}" | gap_problem >/dev/null || refuse_tap "ask: --$field has a gap wider than 40 columns (a tab counts as 8)"
  done
  for field in why does label; do
    if printf '%s' "${!field}" | holds_secret; then refuse_tap "ask: --$field looks like it holds a secret"; fi
  done
  mkdir -p "$RUN_DIR" && chmod 700 "$STATE_DIR" "$RUN_DIR" 2>/dev/null || exit 1
  tmp=$(mktemp "$RUN_DIR/tmp.XXXXXX") || exit 1
  held=                                       # the lock of a replaced entry, until the new one is queued
  trap 'rm -f "$tmp" "$tmp.meta" ${held:+"$held"}' EXIT        # global on purpose: the trap runs after this function returns
  cat > "$tmp" || refuse "ask: could not read the command text"
  [ -n "$(tr -d '[:space:]' < "$tmp")" ] || refuse "ask: the command text is empty"
  if [ -n "$has_cwd" ]; then
    # Stock interactive zsh reads # as a word, so a bash comment can close the conditional early.
    # Treat opening quotes at a word boundary the same way, without rejecting hashes inside words.
    if LC_ALL=C grep -Eq "(^|[[:space:];&|()])['\"]*#" "$tmp"; then
      echo 'pocket: ask: a # comment reads differently in bash and in an interactive zsh; drop the comment, or hand off without --cwd' >&2
      exit 64
    fi
    # Parse the original text alone before embedding it in the conditional.
    if ! "$BASH" -n "$tmp" >/dev/null 2>&1; then
      echo "pocket: ask: the command must be valid shell by itself to carry a folder" >&2
      exit 64
    fi
    # The conditional has no brace group: zsh can treat a } argument as a group terminator.
    # Bypass a user's cd function, which could report success without changing folders.
    quoted_cwd=${cwd//\'/\'\\\'\'}
    if { printf "if builtin cd '%s'; then\n" "$quoted_cwd"; cat "$tmp" && printf '\nfi\n'; } > "$tmp.meta" && mv "$tmp.meta" "$tmp"; then
      :
    else
      refuse "ask: could not add the working directory"
    fi
    # A trailing continuation or unfinished heredoc can consume the added closing fi.
    if ! "$BASH" -n "$tmp" >/dev/null 2>&1; then
      echo "pocket: ask: the command must be valid shell by itself to carry a folder" >&2
      exit 64
    fi
  fi
  n=$(wc -c < "$tmp" | tr -d ' ')
  [ "$n" -le "$MAX_TEXT" ] || refuse "ask: the command text is $n bytes, over $MAX_TEXT"
  [ "$(tr -d '\000' < "$tmp" | wc -c | tr -d ' ')" = "$n" ] || refuse "ask: the command text has a NUL byte"
  reason=$(text_problem < "$tmp") && refuse "ask: $reason"
  reason=$(blank_run_problem < "$tmp") && refuse "ask: $reason"
  reason=$(gap_problem < "$tmp") && refuse "ask: $reason"
  if holds_secret < "$tmp"; then refuse "ask: the command text looks like it holds a secret"; fi
  # A handoff skips only the never-queue list: it is handed to you to run, never run here (run refuses it). Every other
  # check above still applies, so what you paste reads as it runs and holds nothing secret-like.
  if [ "$kind" = ask ] && reason=$(deny_problem < "$tmp"); then echo "refused: $reason" >&2; exit 2; fi   # no entry is written
  # The old entry is locked before the new one is written, so no tap can run it from here on. A write that fails lets it go.
  if [ -n "$old" ]; then
    take_pending "$old" "$who" "nothing queued" "ask: "
    held=$RUN_DIR/$old.lock
  fi
  while :; do
    id=$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')
    [ -e "$RUN_DIR/$id.cmd" ] || [ -e "$RUN_DIR/$id.meta" ] || break
  done
  # The fingerprint comes first, before any line that holds the asker's words, and covers the file's own bytes.
  { printf 'text %s\n' "$(sha < "$tmp")"
    printf 'who %s\nitem %s\ncreated %s\nwhy %s\n' "$who" "$item" "$(date +%s)" "$why"
    [ -z "$label" ] || printf 'label %s\n' "$label"
    [ -z "$does" ] || printf 'does %s\n' "$does"
    [ -z "$mark" ] || printf 'mark %s\n' "$mark"
    [ "$kind" = ask ] || printf 'kind %s\n' "$kind"
  } > "$tmp.meta"
  local unwritten="ask: could not write the entry${old:+; $old is not replaced and still waits}"
  # From here the entry is queued, or about to be: a reader that closes our output early (2>&1 | head -1) must not end the
  # ask before its push and the push record. Not quiet_pipe: that would also drop a "Broken pipe" line a reader that stays should see.
  trap '' PIPE
  { ln "$tmp.meta" "$RUN_DIR/$id.meta" && ln "$tmp" "$RUN_DIR/$id.cmd"; } || refuse "$unwritten"
  chmod 444 "$RUN_DIR/$id.meta" "$RUN_DIR/$id.cmd"
  # before the status, so no entry ever waits without its record
  if [ -n "$has_when_done" ]; then
    ( umask 077; set -C; printf '%s\n%s\n' "$when_done" "$LIMIT" > "$RUN_DIR/$id.whendone" ) || refuse "$unwritten"
  fi
  echo pending > "$RUN_DIR/$id.status" || refuse "$unwritten"
  if [ -n "$old" ]; then
    held=                                     # the old entry stays locked, whatever happens next
    end_entry "$old" superseded "$id" ||
      echo "pocket: ask: $id is queued; $old could not be marked replaced, but its lock keeps it from running" >&2
  fi
  [ -z "$has_when_done" ] || detach whendone_waiter "$id"
  detach whendone_catch_up
  echo "$id"
  # the phone's card shows CARD_LINE characters of each line: say so, so a caller can shorten its own (the ask still waits)
  if [ -n "$does" ]; then
    char_cut "$(headline "$label" "$mark" "$does")" "$CARD_LINE"
    [ "$CHARS" -le "$CARD_LINE" ] || echo "pocket: ask: the card's first line (mark, label and --does) shows $CARD_LINE characters; Full command has it whole" >&2
    char_cut "$why" "$CARD_LINE"
  else
    echo "pocket: ask: no --does, so the push and card lead with --why; add --does \"<what it does>\" so two asks on one item read differently" >&2
    char_cut "$(headline "$label" "$mark" "$why")" "$CARD_LINE"
    [ "$CHARS" -le "$CARD_LINE" ] || echo "pocket: ask: the card's first line (mark, label and --why) shows $CARD_LINE characters; Full command has it whole" >&2
  fi
  [ -z "$does" ] || [ "$CHARS" -le "$CARD_LINE" ] || echo "pocket: ask: the card's second line (--why) shows $CARD_LINE characters; Full command has it whole" >&2
  notify_phone "$id" "$who" "$item" "$why" "$label" "$does" "$mark"
}

# quiet_pipe <command...>: runs it, dropping only the "Broken pipe" lines from stderr, and returns its status. A reader
# that stops early (head -1) is no error, but with SIGPIPE ignored every write that then fails is reported.
quiet_pipe() {
  { "$@" 2>&1 >&3 3>&- | grep -v 'Broken pipe' >&2; return "${PIPESTATUS[0]}"; } 3>&1
}

verb_show() { quiet_pipe show_entry "$1"; }
show_entry() {
  local text hash
  need_id "$1"; entry_exists "$1"; still_shown "$1"
  read_text "$1"
  hash=$(printf '%s' "$text" | sha)
  printf '%s %s\n' "$1" "$hash"
  entry_lead "$1"
  printf 'from %s on %s\n\n' "$(meta_get "$1" who)" "$(meta_get "$1" item)"
  printf '%s' "$text"
}

# The shortcut reads an entry in four parts. `card` is the prompt of its one popup: two short lines, what the ask does
# (mark, label, then --does, or --why with none: the push's title too, so two asks on one item read differently), then
# --why or, with no --does, what Go and Skip do; a handled entry's second line says how it ended. Each line is cut at CARD_LINE characters, so Go, Skip and Full command fit under them
# on an iPhone's sheet at a large text size. `full` is the Full command view: the whole
# lead, who asked and on what, the command and a finished entry's first lines of output. `hash` is what the shortcut
# passes to run and never shows, and `text` is the bare command (shortcuts made before `full`). The cuts are for display
# only: the hash, and run, always cover the whole stored text. Counted in characters, never splitting one (char_cut).
CARD_LINE=60           # characters of each card line; pocket ask says on stderr when it cuts one
CARD_WHOLE=160         # characters of output shown in the full view, its first CARD_OUT_LINES lines cut together
CARD_OUT_LINES=3

# card_line <text>: the text, cut to CARD_LINE characters with " …" when it is longer
card_line() {
  char_cut "$1" "$CARD_LINE"
  if [ "$CHARS" -le "$CARD_LINE" ]; then printf '%s\n' "$1"; else printf '%s …\n' "${1:0:CUT}"; fi
}

# what an ask does, its first line on the card and the push: --does, or --why when it has none
what_line() { if [ -n "$1" ]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }   # does why

# the card's second line: how a handled entry ended, else --why under a --does line, else what Go and Skip do
status_line() {
  handled_line "$1" "$(status_of "$1")" && return
  if [ -n "$(meta_get "$1" does)" ]; then meta_get "$1" why; else printf 'Waiting: %s' "$(buttons_of "$1")"; fi
}

verb_card() {
  need_id "$1"; entry_exists "$1"; still_shown "$1"; check_waiting "$1"
  card_line "$(headline "$(meta_get "$1" label)" "$(meta_get "$1" mark)" "$(what_line "$(meta_get "$1" does)" "$(meta_get "$1" why)")")"
  card_line "$(status_line "$1")"
}

# Full command's own lines, in pocket's words: they state what they found and never call a command safe or risky.
# Above the command, below the asker's words, so nothing the asker wrote comes between: its lines and bytes. Under it, the
# footer: `end of command · fingerprint` and the first 12 characters of the hash `pocket show` prints, then the network
# commands it names and whether it pipes into a shell, each only when there is something to say. A text that imitates
# these lines comes after the counts line and before the real footer, and the counts cover it. Words are matched, not
# parsed: quotes and backslashes are dropped first, so a name inside quotes counts, and a script, bash -c, eval or
# bash <(curl …) can still hide what it runs.
FOOTER_NET='curl wget ssh scp sftp rsync nc ncat socat telnet ftp'
count_line() {  # text; each newline ends a line and text after the last one is one more, so blank lines at the end count
  local n b=${#1}                           # LC_ALL=C: ${#1} counts bytes
  n=$(printf '%s' "$1" | tr -cd '\n' | wc -c | tr -d ' ')
  [ -z "$1" ] || [ "${1: -1}" = $'\n' ] || n=$((n + 1))
  printf '%s line%s · %s byte%s\n' "$n" "$([ "$n" -eq 1 ] || echo s)" "$b" "$([ "$b" -eq 1 ] || echo s)"
}
# the words of a text, one a line: quotes and backslashes dropped, split at whitespace and shell punctuation
# shellcheck disable=SC2020 # a set of characters, each turned into a newline, is what is wanted
footer_words() { printf '%s\n' "$1" | tr -d "\"'\\\\" | tr '|&;()<>`{}$=\t ' '\n\n\n\n\n\n\n\n\n\n\n\n\n\n' | grep -v '^$'; }
# pipe_shell: reads a text and succeeds when a | or |& leads to sh, bash or zsh. Words, not a parser. Quotes and
# backslashes go from each word, but a | inside quotes still counts; an escaped \| does not, and a quote or backslash
# keeps a | or > from joining the next | into || or the >| redirect. After the |, comment lines and redirections are
# skipped, then NAME=value words (a quoted value may hold spaces) and the wrappers sudo, env, command, exec and nohup with
# their options, skipping the value of an option that takes one. Then is the next word a shell? A $(...) or `...` is one
# word, and so is a $NAME or ${...}; inside quotes, ; & ) < > a newline and the other quote are plain characters;
# a redirection's target may hold a quoted blank and ends at ||; and the command after the | ends at ; & || ) or a newline.
# Each | is tried first, quoted or not; when none leads to a shell, only the unquoted ones are, so a | or || inside a
# quoted value, as in env A='x|y' sh, doesn't cut the command short.
pipe_shell() {
  awk 'function plain(s,  r, k, c, set, e, cm) {  # inside quotes or after a backslash, ; & ) < > a newline and a quote are plain characters
      r = ""; set = ";&)<>\n\"\047" (bar ? "|\001" : "")  # q, the open quote, carries from one part to the next; with bar, | and || are plain too
      for (k = 1; k <= length(s); k++) {
        c = substr(s, k, 1)
        if (c == "\\" && q != "\047") { c = substr(s, ++k, 1); if (index(set, c)) c = "\002"; r = r "\\" c; continue }
        if (q == "" && c == "#" && (k == 1 || index(" \t\n;&|()\001", substr(s, k - 1, 1)))) {   # a comment: its quotes open nothing
          e = index(substr(s, k), "\n"); if (!e) e = length(s) - k + 2
          cm = substr(s, k, e - 1); gsub(bar ? "[\"\047|]" : "[\"\047]", "\002", cm); r = r cm; k += e - 2; continue
        }
        if (q == "" && (c == "\"" || c == "\047")) q = c
        else if (c == q) q = ""
        else if (q != "" && index(set, c)) c = "\002"
        else if (q != "" && c == "\001") c = "\004"     # a quoted || ends the command but not the target of a redirection
        else if (q != "" && (c == " " || c == "\t")) c = "\003"   # a quoted blank, a blank once redirections are gone
        r = r c
      }
      return r
    }
    function opens(x,  v) { v = x; if (gsub(/"/, "", v) % 2) return "\""; if (gsub(/\047/, "", v) % 2) return "\047"; return "" }
    function takes(c, o,  k) {  # does option o, such as -u, -iu or --user, take the next word as its value? (getopt: a letter that takes one ends the cluster)
      if (o ~ long) return 1
      if (o !~ /^-[a-z]+$/) return 0
      for (k = 2; k <= length(o); k++) if (index(val[c], " -" substr(o, k, 1) " ")) return k == length(o)
      return 0
    }
    function pipes(t,  n, part, i, s, m, w, j, x, b, cmd, skip, open) {  # does a | in t lead to a shell?
      n = split(t, part, /\|/)                           # a regex: a one-character string also splits at newlines on macOS awk
      q = ""; plain(part[1])                             # a | inside quotes splits too, so a part may start inside quotes
      for (i = 2; i <= n; i++) {
        s = part[i]; sub(/^&/, "", s)
        sub(/^([ \t\n]|#[^\n]*)*/, "", s)                # blank lines and comment lines may follow a |
        while (gsub(/\$\([^()]*\)/, "x", s)) ; gsub(/`[^`]*`/, "x", s); gsub(/\$(\{[^}]*\}|[a-z_][a-z0-9_]*)/, "x", s)   # a substitution or variable is one word
        s = plain(s)
        # plain has masked escaped and nonmatching quotes; a target is one word made from plain or quoted parts, and ends at ||
    gsub(/&?[<>]+&?[ \t]*([^ \t\n;&|()<>"\047\001]|"[^"]*"|\047[^\047]*\047)*/, " ", s); gsub(/\003/, " ", s)
        if (match(s, /[;&\n\001\004)]/)) s = substr(s, 1, RSTART - 1)   # where the command ends
        gsub(/[\t(`]/, " ", s); gsub(/[{}$]/, "", s)
        m = split(s, w, " "); cmd = ""; skip = 0; open = ""
        for (j = 1; j <= m; j++) {
          x = w[j]; b = x; gsub(/["\\\047\002]/, "", b)
          if (open != "") { if (index(x, open)) open = ""; continue }   # the rest of a quoted value
          if (skip) { skip = 0; open = opens(x); continue }
          if (b ~ /^[a-z_][a-z0-9_]*=/) { open = opens(x); continue }
          if (b ~ /^[0-9]*$/) continue                   # the 2 left of 2>/dev/null, or nothing left (a lone quote)
          if (cmd == "command" && b ~ /^-[a-z]*v/) break   # command -v and -V print a path and run nothing
          if (b ~ /^-/) { if (cmd != "" && takes(cmd, b)) skip = 1; continue }
          sub(/.*\//, "", b)
          if (b != "" && b in val) { cmd = b; continue }
          if (b == "sh" || b == "bash" || b == "zsh") return 1
          break
        }
      }
      return 0
    }
    BEGIN { val["sudo"] = " -u -g -c -d -p -r -t "; val["env"] = " -u -c -p -l "; val["exec"] = " -a "; val["command"] = val["nohup"] = " "
            long = "^--(user|group|chdir|close-from|prompt|role|type|other-user|command-timeout|unset|chroot|host|login-class)$" }
    { t = t $0 "\n" }
    END {
      gsub(/\\\\/, "\002", t); gsub(/\\\n/, "", t)      # an escaped backslash is a plain character; a line continuation goes
      gsub(/\\[ \t|]/, "\002", t); gsub(/\\>/, ">\002", t)  # an escaped blank stays in its word, an escaped | is no pipe, an escaped > joins nothing
      gsub(/\|\|/, "\001", t); gsub(/>\|/, ">", t)       # || is no pipe, and >| is a redirect
      if (pipes(t)) exit 0                               # first each | counts, quoted or not, as the docs say
      # then only an unquoted | does, first with each $(...) and `...` made one word, so quotes nested in one do no harm
      u = t; while (gsub(/\$\([^()]*\)/, "x", u)) ; gsub(/`[^`]*`/, "x", u)
      q = ""; bar = 1; u = plain(u); bar = 0
      if (pipes(u)) exit 0
      q = ""; bar = 1; t = plain(t); bar = 0             # and as written, for a pipe inside a $(...) or one made of an odd ( or `
      exit !pipes(t)
    }'
}
footer_lines() {  # text hash
  local nets low
  printf 'end of command · fingerprint %s\n' "${2:0:12}"
  # matched as the disk finds them: a Mac's disk runs CURL as curl and SH as sh, so words are folded as the never-queue list folds them
  low=$(printf '%sx' "$1" | fold_case) || low="${1}x"; low=${low%x}
  nets=$(footer_words "$low" | awk -v list=" $FOOTER_NET " '
    { w = $0; sub(/.*\//, "", w); if (index(list, " " w " ") && !seen[w]++) out = out (out ? ", " : "") w }
    END { if (out != "") print out }')
  [ -z "$nets" ] || printf 'network: %s\n' "$nets"
  if printf '%s\n' "$low" | pipe_shell; then
    echo 'pipes into sh'
  fi
}

verb_full() {
  local text line out
  need_id "$1"; entry_exists "$1"; still_shown "$1"
  read_text "$1"
  entry_lead "$1"
  line=$(handled_line "$1" "$(status_of "$1")") || line="Waiting: $(buttons_of "$1")"
  printf '%s\n' "$line"
  [ ! -f "$RUN_DIR/$1.reason" ] || echo "refused: $(cat "$RUN_DIR/$1.reason")"
  printf 'from %s on %s\n\n' "$(meta_get "$1" who)" "$(meta_get "$1" item)"
  count_line "$text"
  # the text as stored; a newline only when it has none at the end, so each line the counts name shows, blank ones too
  printf '%s' "$text"; [ "${text: -1}" = $'\n' ] || printf '\n'
  footer_lines "$text" "$(printf '%s' "$text" | sha)"
  [ -s "$RUN_DIR/$1.out" ] || return 0
  # bytes first (char_cut walks them one by one), then cleaned
  out=$(head -n "$CARD_OUT_LINES" "$RUN_DIR/$1.out" | head -c 1000 | clean_text cut)
  char_cut "$out" "$CARD_WHOLE"
  [ "$CHARS" -le "$CARD_WHOLE" ] || out="${out:0:CUT} …"
  printf '\n--- output\n%s\n' "$out"
}
verb_hash() {   # no trailing newline: Shortcuts splices the result into the next command; a handoff has no hash for Go to send
  local text text_hash; need_id "$1"; entry_exists "$1"; still_shown "$1"
  if is_handoff "$1"; then
    check_waiting "$1"
    printf handoff
    return
  fi
  read_text "$1"; printf '%s' "$text_hash"
}   # no trailing newline: Shortcuts splices the result into the next command
verb_text() { local text; need_id "$1"; entry_exists "$1"; still_shown "$1"; read_text "$1"; printf '%s' "$text"; }

# copy: a handoff's text, to be put on the phone's clipboard; after the first copy it stays copyable until withdrawn.
# The text checks run again, as run's do: the entry may have been edited since ask, and what is pasted must read as it runs.
verb_copy() {
  local text reason st
  need_id "$1"; entry_exists "$1"
  is_handoff "$1" || refuse_tap "copy takes a handoff; Go runs an ask"
  st=$(status_of "$1")                             # only a pending handoff can expire
  refuse_ended "$1" "$st"
  case $st in pending|handed) ;; *) refuse_handled "$1" ;; esac
  read_text "$1"   # checked before the lock, as run does, so a refusal leaves the entry free for Skip
  reason=$(printf '%s' "$text" | text_problem) && refuse_tap "$reason"
  reason=$(printf '%s' "$text" | blank_run_problem) && refuse_tap "$reason"
  reason=$(printf '%s' "$text" | gap_problem) && refuse_tap "$reason"
  if printf '%s' "$text" | holds_secret; then refuse_tap "the command text looks like it holds a secret"; fi
  # The clipboard gets the text without its trailing newlines (--cwd's closing fi has one) or blank last lines: pasted
  # into a shell without bracketed paste, a newline after the last command would run it before it could be read.
  local blank_last=$'\n''[[:blank:]]*$'
  while [[ $text =~ $blank_last ]]; do text=${text%$'\n'*}; done
  if [ "$st" = handed ]; then
    # No lock or status write: preserve the first copy time and never restore a withdrawn entry.
    [ "$(status_of "$1")" = handed ] || refuse_handled "$1"
    tap_word=copied-again
    log_before_answer 0
    printf '%s\n' "$(handled_line "$1" handed)" >&2
    printf '%s' "$text"
    return
  fi
  end_by_tap "$1" handed copy refuse
  tap_word=copied
  log_before_answer 0
  printf '%s' "$text"
}

verb_skip() {
  need_id "$1"; entry_exists "$1"
  [ "$(status_of "$1")" = pending ] || report_handled "$1"
  end_by_tap "$1" skipped skip report
  tap_word=skipped
  log_before_answer 0
  print_result "$1"
}

refuse_go_on_handoff() {  # id; Go never runs a handoff
  [ "$(status_of "$1")" = pending ] || report_handled "$1"
  check_waiting "$1"
  refuse_tap "$OLD_SHORTCUT"
}
# A run that cannot be set up never starts the command. Output and exit code go before the status, as in verb_run.
run_unprepared() {
  tap_word=not-started
  echo "pocket could not prepare the run; the command was not started" > "$RUN_DIR/$1.out"
  echo 1 > "$RUN_DIR/$1.rc"
  echo failed > "$RUN_DIR/$1.status"
  log_before_answer 1
  print_result "$1"
  exit 1
}
