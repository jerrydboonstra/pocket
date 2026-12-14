#!/usr/bin/env bash
# Tests for pocket push: one Pushover request whose keys come from two key commands. No network leaves this computer:
# curl is a stub that records its arguments, standard input and environment, except in the last part, where the real curl
# is pointed at a server on loopback to read back what it sends.
# Run with: bash tests/test-push.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX); server=; trap '[ -z "$server" ] || kill "$server" 2>/dev/null; rm -rf "$T"' EXIT
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
unset PHONE_NOTIFY
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny POCKET_STATE_DIR=$T/state
REAL_CURL=$(command -v curl) || REAL_CURL=
mkdir -p "$T/bin" "$T/keys" "$T/seen"
export SEEN=$T/seen

# the planted keys: recognisable, and never a real one
UKEY=FAKEuserkey-canary-4c1d
AKEY=FAKEapptoken-canary-9e2b
printf '%s\n' "$UKEY" > "$T/keys/user"
printf '%s\n' "$AKEY" > "$T/keys/app"
cat > "$T/bin/keycmd" <<'STUB'
#!/usr/bin/env bash
cat "$1"
STUB
cat > "$T/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf 'run\n' >> "$SEEN/runs"
printf '%s\n' "$@" > "$SEEN/argv"
env > "$SEEN/env"
cat > "$SEEN/stdin"
if [ -n "${STUB_CURL_FAIL:-}" ]; then
  echo "curl: (6) Could not resolve host: api.pushover.net${STUB_ECHO:+ $(cat "$STUB_ECHO")}" >&2
  printf '\n000'; exit 6
fi
printf '\n%s' "${STUB_CODE:-200}"
STUB
chmod +x "$T/bin/keycmd" "$T/bin/curl"
export POCKET_PUSH_USER_KEY_COMMAND="$T/bin/keycmd $T/keys/user"
export POCKET_PUSH_APP_TOKEN_COMMAND="$T/bin/keycmd $T/keys/app"

# push <args...>: runs it with the stub curl; leaves rc, $T/out and $T/err
push() { rm -f "$SEEN"/*; PATH=$T/bin:$PATH "$pocket" push "$@" >"$T/out" 2>"$T/err"; rc=$?; }
requests() { if [ -f "$SEEN/runs" ]; then wc -l < "$SEEN/runs" | tr -d ' '; else echo 0; fi; }
# the fields curl was given, one `name=value` a line, as written in its config
fields() { sed -n 's/^form-string = "\(.*\)"$/\1/p' "$SEEN/stdin"; }
held() { local c=$1; shift; grep -r -a -F -e "$c" -- "$@" 2>/dev/null | wc -l | tr -d ' '; }

# 1: every field, and the keys on standard input only
push 'The title' 'A <b>bold</b> message' 0 https://example.org/x Open html
check "all fields: exit 0" "$rc" 0
check "all fields: one request" "$(requests)" 1
check "all fields: what curl was given" "$(fields)" "token=$AKEY
user=$UKEY
title=The title
message=A <b>bold</b> message
priority=0
url=https://example.org/x
url_title=Open
html=1"
check "all fields: nothing else in curl's config" "$(grep -c . "$SEEN/stdin")" 8
check "curl reads no .curlrc, caps at 15 seconds and posts to Pushover" "$(head -1 "$SEEN/argv") $(grep -c -x -e '15' "$SEEN/argv") $(tail -1 "$SEEN/argv")" "-q 1 https://api.pushover.net/1/messages.json"
check "the user key is in no argument or environment of curl" "$(held $UKEY "$SEEN/argv" "$SEEN/env")" 0
check "the app token is in no argument or environment of curl" "$(held $AKEY "$SEEN/argv" "$SEEN/env")" 0
check "no key on stdout or stderr" "$(held $UKEY "$T/out" "$T/err") $(held $AKEY "$T/out" "$T/err")" "0 0"
check "a sent push says nothing" "$(cat "$T/out" "$T/err" | wc -c | tr -d ' ')" 0

# 2: no link: exactly token, user, title, message and priority
push T M
check "no link: exit 0" "$rc" 0
check "no link: exactly five fields" "$(cat "$SEEN/stdin")" "form-string = \"token=$AKEY\"
form-string = \"user=$UKEY\"
form-string = \"title=T\"
form-string = \"message=M\"
form-string = \"priority=0\""
push T M 1 '' '' html
check "empty link with html: no url fields" "$(fields | cut -d= -f1 | tr '\n' ' ')" "token user title message priority html "
check "priority 1" "$(fields | grep '^priority=')" "priority=1"
push T M -1 '' '' ''
check "priority -1, empty html" "$(fields | grep '^priority=') $(fields | grep -c '^html=')" "priority=-1 0"
push T M '' ''
check "an empty priority is 0" "$rc $(fields | grep '^priority=')" "0 priority=0"
push T M 0 'shortcuts://run-shortcut?name=Pocket&input=text&text=0123abcd' 'Open in Pocket'
check "a shortcuts:// link is taken" "$rc $(fields | grep -c '^url=shortcuts://')" "0 1"
push T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=planner-f3' 'Attach to planner-f3'
check "an Attach link with a plain session name is taken" "$rc $(fields | grep -c -x 'url=shortcuts://run-shortcut?name=Attach&input=text&text=planner-f3')" "0 1"
push T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=pocket:w.1_x'
check "an Attach link with . : _ - in the name is taken" "$rc" 0
push T M 0 'shortcuts://run-shortcut?name=Pocket&input=text&text=a%20b'
check "another shortcut's link is not held to the session-name rule" "$rc" 0
push T M 0 http://example.org/
check "an http:// link with no title" "$rc $(fields | cut -d= -f1 | tr '\n' ' ')" "0 token user title message priority url "

# 3: each argument error: exit 2, the usage line, no request
bad() {  # name args...
  local name=$1; shift
  push "$@"
  check "$name: exit 2, usage, no request" "$rc $(grep -c '^usage: pocket push TITLE MESSAGE' "$T/err") $(requests)" "2 1 0"
}
bad "no arguments"
bad "no message" T
bad "an empty title" '' M
bad "an empty message" T ''
bad "seven arguments" T M 0 https://example.org/ Open html more
bad "priority 2" T M 2
bad "priority high" T M high
bad "priority -2" T M -2
bad "a link with a newline" T M 0 $'https://a\nb'
bad "html in the link's place" T M 0 html
bad "a link with another scheme" T M 0 ftp://example.org/
bad "a file link" T M 0 file:///etc/passwd
bad "a scheme with nothing after it" T M 0 https://
bad "a link title with no link" T M 0 '' Open
bad "another sixth word" T M 0 '' '' HTML
# an Attach tap link: its text, percent-decoded, may hold only a session name's characters [A-Za-z0-9._:-]
bad "an Attach link whose text decodes to two lines" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=a%0Arm'
bad "an Attach link whose text holds ;" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=a;rm'
bad "an Attach link whose text decodes to ;" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=a%3Brm'
bad "an Attach link whose text is double-encoded" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=a%250Arm'
bad "an Attach link whose text holds a space" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=a%20b'
bad "an Attach link with a NUL" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=a%00b'
bad "an Attach link with a bad escape" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=a%zz'
bad "an Attach link, text before name" T M 0 'shortcuts://run-shortcut?text=a%0Arm&name=Attach&input=text'
bad "an attach link in lower case" T M 0 'shortcuts://run-shortcut?name=attach&input=text&text=a%0Arm'
bad "an Attach link whose name is percent-encoded" T M 0 'shortcuts://run-shortcut?name=%41ttach&input=text&text=a%3Brm'
bad "an Attach link whose text key is percent-encoded" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&t%65xt=a%0Arm'
bad "an Attach link whose name key is percent-encoded" T M 0 'shortcuts://run-shortcut?%6eame=Attach&input=text&text=a%0Arm'
bad "an Attach link with a bad text before a good one" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=a%0Arm&text=planner-f3'
bad "an Attach link behind a second name" T M 0 'shortcuts://run-shortcut?name=Attach&name=Pocket&input=text&text=a%0Arm'
bad "an Attach link with the path in capitals" T M 0 'shortcuts://RUN-SHORTCUT?name=Attach&input=text&text=a%0Arm'
bad "an Attach link with an accented letter" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=%C3%A9'
bad "an Attach link whose name ends at a fragment" T M 0 'shortcuts://run-shortcut?text=a%0Arm&input=text&name=Attach#x'
bad "an Attach link in Apple's x-callback form" T M 0 'shortcuts://x-callback-url/run-shortcut?name=Attach&input=text&text=a%0Arm'
bad "an Attach link with a slash before the query" T M 0 'shortcuts://run-shortcut/?name=Attach&input=text&text=a%0Arm'
bad "an Attach link with a glob character" T M 0 'shortcuts://run-shortcut?name=Attach&input=text&text=*'

# a title, message or link title that looks like it holds a secret: refused, the value nowhere
S="gh""p_CANARYfakefakefakefake1234"
for case_ in title message url_title; do
  case $case_ in
    title) push "$S" M ;;
    message) push T "see $S" ;;
    url_title) push T M 0 https://example.org/ "$S" ;;
  esac
  check "a secret in the $case_: refused with no request" "$rc $(requests)" "2 0"
  check "a secret in the $case_: one line, without it" "$(wc -l < "$T/err" | tr -d ' ') $(held "$S" "$T/out" "$T/err")" "1 0"
done
sha=0123456789012345678901234567890123456789
push "tip TIP=$sha" "<b>at TIP=$sha</b>" 0 '' '' html
check "a TIP=<hash> is no secret, bold or not" "$rc $(requests)" "0 1"
push T "<a href=\"https://x\">$S</a>" 0 '' '' html
check "a secret inside other html is still refused" "$rc $(requests)" "2 0"
push T "$(printf 'A%.0s' {1..24})<i>$(printf 'B%.0s' {1..24})</i>" 0 '' '' html
check "a secret split by a bold or italic tag is refused" "$rc $(requests)" "2 0"
for case_ in title message url_title; do
  case $case_ in
    title) push "$S" M; field=TITLE ;;
    message) push T "$S"; field=MESSAGE ;;
    url_title) push T M 0 https://example.org/ "$S"; field=URL_TITLE ;;
  esac
  check "the refusal names $field" "$(cat "$T/err")" "pocket: push: $field looks like it holds a secret"
done
long=$(printf 'a%.0s' {1..60})
push T M 0 "https://example.org/$long"
check "a long link is not checked" "$rc $(requests)" "0 1"
# links in the message are left out of the check: bare, or in an href
for link in "https://example.org/$long" "http://example.org/$long" "shortcuts://run-shortcut?name=$long"; do
  push T "see $link now"
  check "a long ${link%%:*} link in the message passes" "$rc $(requests)" "0 1"
  push T "<a href=\"$link\">here</a>" 0 '' '' html
  case $link in
    shortcuts:*) check "a shortcuts link in an href is refused" "$rc $(requests)" "2 0" ;;
    *) check "a long ${link%%:*} link in an href passes" "$rc $(requests)" "0 1" ;;
  esac
  push T "see $link and $S"
  check "a secret outside the ${link%%:*} link is refused" "$rc $(requests) $(held "$S" "$T/out" "$T/err")" "2 0 0"
done
push T "<a href=\"https://example.org/$long\">$S</a>" 0 '' '' html
check "a secret as the link's text is refused" "$rc $(requests)" "2 0"
push T "ftp://example.org/$long"
check "another scheme's link is checked" "$rc $(requests)" "2 0"

# an html message links only to http and https
refusal="pocket: push: a link in an html message must start with http:// or https://; give a shortcuts:// link as the URL"
sc='shortcuts://run-shortcut?name=Attach&input=text&text=a%0Ab'
for m in "<a href=\"$sc\">x</a>" "<A HREF=\"SHORTCUTS://RUN-SHORTCUT?NAME=ATTACH\">x</A>" "<a href=$sc>x</a>" \
    '<a href="&#115;hortcuts://x">x</a>' '<a href="shortcuts&colon;//x">x</a>' "open $sc now" 'SHortCuts:x' \
    '<a href="ftp://x">x</a>' '<a href=https://x>x</a>' '<a href = "https://x">x</a>' '<a href>x</a><a href="x">y</a>' \
    '<a title=">" href="file:///x">x</a>' '<a title="a<b" href=x>x</a>' $'<a\nhref\n="https://x">x</a>' \
    "<a title='href=\"https://' href=javascript:x x='\"'>x</a>" '<a/href=x>x</a>' '<a href="https://ok">y</a> <a href="x">z</a>' '<a href=x' \
    '<a title="<b>" href="ftp://x">x</a>' \
    '<a y=a"b title=">" href="&#115;hortcuts://run-shortcut?name=Attach&input=text&text=a%0Ab">x</a>' \
    '<a y=a"b title=">" href="ftp://x">x</a>' "<a y=a'b title='>' href=ftp://x>x</a>" '<a"b title=">" href="ftp://x">x</a>' \
    '<a x="y"z=">" href=ftp://x>x</a>'; do
  push T "$m" 0 '' '' html
  check "html refused: $m" "$rc $(requests) $(head -n 1 "$T/err")" "2 0 $refusal"
done
for m in '<a href="http://x.example/a?b=1&c=2">x</a>' "<a href='HTTPS://x.example/'>x</a>" '<A HREF="https://x.example">x</A> <a>y</a> <b>z</b>' \
    '<a href="https://a" title="t > u">x</a><a href="https://b">y</a>' 'type href=x in the file' '<font color="#1e88e5">href=x</font>' '<b>x</b> then href=y' 'a < b, href=y' \
    '<font color=#fff>x</font><a title="a>b" href="https://x">y</a>'; do
  push T "$m" 0 '' '' html
  check "html sent: $m" "$rc $(requests)" "0 1"
done
push T "open shortcuts://x or <not html>"
check "a plain message may mention a shortcuts link" "$rc $(requests)" "0 1"

# 4: Pushover refuses, or curl fails
STUB_CODE=400 push T M
check "HTTP 400: exit 1 and the line" "$rc $(cat "$T/err")" "1 pocket: push: Pushover returned HTTP 400"
STUB_CODE=500 push T M
check "HTTP 500: exit 1" "$rc" 1
STUB_CURL_FAIL=1 push T M
check "curl fails: exit 1 with curl's reason" "$rc $(cat "$T/err")" "1 pocket: push: curl: (6) Could not resolve host: api.pushover.net"
STUB_CURL_FAIL=1 STUB_ECHO=$T/keys/user push T M
check "curl's reason holding a key: the key is cut out" "$rc $(held $UKEY "$T/out" "$T/err") $(grep -c -F '[redacted]' "$T/err")" "1 0 1"

# 5: each bad key command: exit 1, one line naming the setting, no request, no value
printf 'two-%s\nlines\n' "$UKEY" > "$T/keys/two"
: > "$T/keys/none"
printf '\n' > "$T/keys/blank"
printf 'ctl-%s\001\n' "$UKEY" > "$T/keys/ctl"
cat > "$T/bin/failcmd" <<STUB
#!/usr/bin/env bash
echo "$UKEY"
echo "$UKEY" >&2
exit 7
STUB
printf '#!/bin/sh\necho %s\n' "$UKEY" > "$T/bin/noexec"
chmod +x "$T/bin/failcmd"
for setting in push_user_key_command push_app_token_command; do
  var=POCKET_$(printf '%s' "$setting" | tr '[:lower:]' '[:upper:]')
  keep=${!var}
  for case_ in "unset|" "missing|$T/bin/nothing" "not executable|$T/bin/noexec" "a folder|$T/bin" "exits non-zero|$T/bin/failcmd" \
      "prints nothing|$T/bin/keycmd $T/keys/none" "prints a blank line|$T/bin/keycmd $T/keys/blank" \
      "prints two lines|$T/bin/keycmd $T/keys/two" "prints a control byte|$T/bin/keycmd $T/keys/ctl"; do
    name="$setting ${case_%%|*}"
    export "$var=${case_#*|}"
    [ "${case_%%|*}" != unset ] || unset "$var"
    push T M
    check "$name: exit 1, no request" "$rc $(requests)" "1 0"
    check "$name: one line naming the setting" "$(wc -l < "$T/err" | tr -d ' ') $(grep -c -F "$setting" "$T/err")" "1 1"
    check "$name: no value printed" "$(held $UKEY "$T/out" "$T/err") $(wc -c < "$T/out" | tr -d ' ')" "0 0"
  done
  export "$var=$keep"
done
POCKET_PUSH_USER_KEY_COMMAND=keycmd push T M
check "a key command that is not an absolute path: exit 2, no request" "$rc $(requests) $(grep -c 'push_user_key_command must be an absolute path' "$T/err")" "2 0 1"
POCKET_PUSH_USER_KEY_COMMAND=$UKEY push T M
check "a key pasted where its command goes is not repeated" "$rc $(held $UKEY "$T/out" "$T/err")" "2 0"

# the key command runs without a shell: shell characters are plain arguments
cat > "$T/bin/argcmd" <<'STUB'
#!/usr/bin/env bash
printf '%s|' "$@" > "$SEEN/keyargs"
echo FAKEargkey
STUB
chmod +x "$T/bin/argcmd"
POCKET_PUSH_USER_KEY_COMMAND="$T/bin/argcmd get  \$(id) ;touch $T/ran *" push T M
check "no shell: the words arrive as they are" "$rc $(cat "$SEEN/keyargs")" "0 get|\$(id)|;touch|$T/ran|*|"
check "no shell: nothing ran" "$([ -e "$T/ran" ] && echo ran || echo quiet)" quiet

# the environment cannot make bash print or export a key
rm -f "$SEEN"/*
env SHELLOPTS=allexport:xtrace:verbose out=x token=x user=x PUSH_KEY=x PATH="$T/bin:$PATH" "$pocket" push T M >"$T/out" 2>"$T/err"; rc=$?
check "exported names and shell options: sent" "$rc $(requests)" "0 1"
check "exported names and shell options: no key in curl's environment or arguments" "$(held $UKEY "$SEEN/argv" "$SEEN/env") $(held $AKEY "$SEEN/argv" "$SEEN/env")" "0 0"
check "exported names and shell options: no key traced to stderr" "$(held $UKEY "$T/out" "$T/err") $(held $AKEY "$T/out" "$T/err")" "0 0"

# backend: none sends nothing and says so once
POCKET_PUSH_BACKEND=none push T M
check "push_backend=none: exit 0, no request" "$rc $(requests)" "0 0"
check "push_backend=none: says so once, on stderr" "$(cat "$T/err") $(wc -c < "$T/out" | tr -d ' ')" "pocket: push: push_backend=none, nothing sent 0"
POCKET_PUSH_BACKEND=none push T M 2
check "push_backend=none still checks the arguments" "$rc" 2
POCKET_PUSH_BACKEND=ntfy push T M
check "another backend is refused" "$rc $(requests)" "2 0"
# push is for a shell: the phone's key cannot send
rm -f "$SEEN"/*
SSH_ORIGINAL_COMMAND='push T M' PATH=$T/bin:$PATH "$pocket" --door >"$T/out" 2>"$T/err"; rc=$?
check "push over the phone key is refused" "$rc $(requests)" "2 0"
check "push leaves no state behind" "$([ -e "$T/state" ] && echo there || echo none)" none

# what the real curl sends: every character of a field arrives as it was given
if [ -n "$REAL_CURL" ] && command -v python3 >/dev/null 2>&1; then
  cat > "$T/server.py" <<'PY'
import email, email.policy, http.server, json, sys

class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        head = b"Content-Type: " + self.headers["Content-Type"].encode() + b"\r\n\r\n"
        msg = email.message_from_bytes(head + body, policy=email.policy.HTTP)
        fields = {p.get_param("name", header="content-disposition"): p.get_payload(decode=True).decode() for p in msg.iter_parts()}
        with open(sys.argv[1], "w") as out:
            json.dump(fields, out, sort_keys=True)
        self.send_response(200)
        self.end_headers()

    def log_message(self, *args):
        pass

s = http.server.HTTPServer(("127.0.0.1", 0), H)
with open(sys.argv[2], "w") as out:
    out.write(str(s.server_port))
s.serve_forever()
PY
  python3 -I "$T/server.py" "$T/got.json" "$T/port" &
  server=$!
  for _ in $(seq 100); do [ -s "$T/port" ] && break; sleep 0.1; done
  mkdir -p "$T/real"
  # the real curl, with the Pushover address (the last argument) swapped for the loopback one
  cat > "$T/real/curl" <<STUB
#!/usr/bin/env bash
args=("\$@"); unset "args[\${#args[@]}-1]"
exec $REAL_CURL "\${args[@]}" --noproxy '*' "http://127.0.0.1:$(cat "$T/port")/"
STUB
  chmod +x "$T/real/curl"
  printf 'k"e\\y;type=x\n' > "$T/keys/odd"
  message=$'@/etc/hosts\n<b>"q"</b> back\\slash \\n literal;type=text/plain\ttab\r\n'
  POCKET_PUSH_USER_KEY_COMMAND="$T/bin/keycmd $T/keys/odd" PATH=$T/real:$PATH "$pocket" push '</etc/hosts' "$message" 0 'https://example.org/?a=1&b="2"' '@x' html >"$T/out" 2>"$T/err"; rc=$?
  check "real curl: exit 0" "$rc $(cat "$T/err")" "0 "
  want=$(MESSAGE=$message UKEY_ODD='k"e\y;type=x' AKEY=$AKEY python3 -I -c 'import json, os
print(json.dumps({"token": os.environ["AKEY"], "user": os.environ["UKEY_ODD"], "title": "</etc/hosts", "message": os.environ["MESSAGE"],
  "priority": "0", "url": "https://example.org/?a=1&b=\"2\"", "url_title": "@x", "html": "1"}, sort_keys=True), end="")')
  check "real curl: every field arrives as given, no @ or < file read" "$(cat "$T/got.json")" "$want"
else
  echo "FAIL real curl: curl and python3 are needed"; fail=1
fi
exit $fail
