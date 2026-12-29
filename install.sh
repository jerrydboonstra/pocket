#!/usr/bin/env bash
# Installs pocket for this user: bin/pocket (its parts in bin/pocket.d/ joined into one file, with this folder's VERSION written in) to ~/.local/bin/pocket, lib/ to ~/.local/share/pocket/lib/ (pocket finds it
# there), the shortcut's icon to ~/.local/share/pocket/assets/, tell-meow to ~/.local/share/pocket/, and ~/.local/bin/phone
# as a two-line wrapper that runs pocket. --tell-meow sets up delivery to Cat Herder sessions in the named queue folders.
# Older ssh key lines need pocket key add to add --door. A phone that is not this wrapper is left alone unless --force.
# Safe to run again: a file that is already right is not touched. Bash 3.2 compatible.
# Usage: ./install.sh [--force] [--tell-meow [<folder>...]]
set -eu
die() { echo "install: $1" >&2; exit 1; }

force=no; setup_tell=no
if [ "${1:-}" = --force ]; then force=yes; shift; fi
if [ "${1:-}" = --tell-meow ]; then setup_tell=yes; shift; fi
[ "$setup_tell" = yes ] || [ $# -eq 0 ] || die "unknown argument: $1 (usage: ./install.sh [--force] [--tell-meow [<folder>...]])"
here=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
bin=$HOME/.local/bin
share=$HOME/.local/share/pocket
wrap=$bin/phone
tell_program=$share/tell-meow
config_dir=$HOME/.config/pocket
config=$config_dir/config
queues=$config_dir/tell-queues
script_bash=/opt/homebrew/bin/bash; [ -x "$script_bash" ] || script_bash=$(command -v bash)
[ ! -e "$(command -v bash).no-homebrew" ] || script_bash=$(command -v bash)   # tests/helpers/suite.sh, under an old bash
old=$(printf '#!/usr/bin/env bash\nexec %q "$@"' "$bin/pocket")
want=$(printf '#!%s -p\nexec %q "$@"' "$script_bash" "$bin/pocket")

# all the refusals come before the first write
[ -f "$here/bin/pocket" ] && [ -f "$here/lib/config.sh" ] && [ -f "$here/assets/shortcut-icon.png" ] &&
  [ -f "$here/examples/tell-meow" ] && [ -f "$here/VERSION" ] ||
  die "run this from pocket's own folder"
version=$(cat "$here/VERSION")
case $version in ''|*[!0-9.]*) die "VERSION is not a version number" ;; esac
# pocket is installed as one file: its parts joined by bin/pocket.d/assemble.sh, which refuses before printing a byte if any is wrong.
# Joined here, among the refusals, so nothing is written when it refuses. Its own status is read, not the end of a pipe.
[ -f "$here/bin/pocket.d/assemble.sh" ] || die "bin/pocket.d/assemble.sh is missing: run this from pocket's own folder"
assembled=$(mktemp) || die "cannot make a temporary file"
trap 'rm -f "$assembled"' EXIT
"$BASH" "$here/bin/pocket.d/assemble.sh" "$here/bin/pocket" > "$assembled" || die "bin/pocket cannot be assembled from its parts"
[ ! -d "$wrap" ] || die "$wrap is a folder; move it away first"
[ ! -d "$tell_program" ] || die "$tell_program is a folder; move it away first"
if [ -e "$wrap" ] || [ -L "$wrap" ]; then
  got=$(cat -- "$wrap" 2>/dev/null) || got=
  if [ -L "$wrap" ] || { [ "$got" != "$want" ] && [ "$got" != "$old" ]; }; then
    [ $force = yes ] || die "$wrap is there and is not pocket's wrapper; run ./install.sh --force to replace it"
  fi
fi

# Use the same config loader as pocket, without caller overrides. Keep its diagnostics out of a plain install and
# of the one-line setup refusal. Calling the loader in an if condition also lets it handle its own nonzero statuses.
# shellcheck source=lib/config.sh
. "$here/lib/config.sh"
load_tell_config() (
  unset "${!POCKET_@}" "${!PHONE_@}"
  if pocket_config_load; then printf '%s' "$cfg_tell_command"; else return 1; fi
)
account_home=$(_pocket_account_home 2>/dev/null) || account_home=
# Keep this path identical to whendone_fire's in bin/pocket.
tell_path="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$account_home/.local/bin"
tell_problem=; tell_active=no; names_needed=no
# What ask accepts after --when-done once --tell-meow has run: meow's own <host>:<session>, or one of its role words, whole.
tell_names_pattern='[A-Za-z0-9._-]+:[A-Za-z0-9._-]+|worker|reviewer|associate|orchestrator|coordinator|solo|planner|integrator|chief|contact|owner'
if [ -z "$account_home" ] || [ "$HOME" != "$account_home" ]; then
  tell_problem="HOME must be your account's home folder to set up tell-meow"
elif [[ $tell_program = *[[:cntrl:]]* ]]; then
  tell_problem="the account home path has a control character"
elif ! PATH="$tell_path" type -P meow >/dev/null 2>&1; then
  tell_problem="meow is not on pocket's PATH ($tell_path); link meow into ~/.local/bin"
elif ! tell_value=$(load_tell_config 2>/dev/null); then
  tell_problem="pocket cannot load $config; fix your config first"
elif [ -f "$config" ] && grep -q -E '^[[:blank:]]*tell_command[[:blank:]]*=' "$config"; then
  tell_active=yes
  [ "$tell_value" = "$tell_program" ] || tell_problem="$config already has a tell_command line; change it yourself"
fi

queue_folders=()
if [ "$setup_tell" = yes ]; then
  [ -z "$tell_problem" ] || die "$tell_problem"
  for f in "$config" "$queues"; do
    if [ -e "$f" ] || [ -L "$f" ]; then
      [ -f "$f" ] && [ -r "$f" ] && [ -w "$f" ] || die "$f must be a writable regular file"
    fi
  done
  for folder in "$@"; do
    case $folder in
      '') die "queue folder path is empty" ;;
      *$'\n'*|*$'\r'*) die "queue folder path has a line break" ;;
      -) folder=./- ;;
    esac
    # A sentinel preserves a trailing newline in the resolved path so it cannot become a different folder.
    absolute=$(CDPATH='' cd -- "$folder" 2>/dev/null && printf '%sx' "$PWD") || die "queue folder does not exist: $folder"
    absolute=${absolute%x}
    case $absolute in *$'\n'*|*$'\r'*) die "queue folder path has a line break" ;; esac
    queue_folders+=("$absolute")
  done
  if [ $# -eq 0 ] && { [ ! -f "$queues" ] || ! grep -q '^/' "$queues"; }; then
    die "name a queue folder or list one in $queues"
  fi
  # a tell_names line you wrote stays; a commented line is not one, and an empty value counts
  if [ ! -f "$config" ] || ! grep -q -E '^[[:blank:]]*tell_names[[:blank:]]*=' "$config"; then names_needed=yes; fi
  # An absent file or a new config backup needs a writable parent, possibly above a not-yet-created config folder.
  if [ "$tell_active" = no ] || [ "$names_needed" = yes ] || [ ! -e "$queues" ]; then
    parent=$config_dir
    while [ ! -e "$parent" ] && [ ! -L "$parent" ]; do
      parent=${parent%/*}; parent=${parent:-/}
    done
    [ -d "$parent" ] && [ -w "$parent" ] && [ -x "$parent" ] || die "$parent must be a writable folder"
  fi
fi

tmp=
trap '[ -z "$tmp" ] || rm -f "$tmp"; rm -f "$assembled"' EXIT
# put <source> <target> <mode> [pocket]: compare the installed bytes, including the privileged shebang.
# Copy through a temp file beside the target, so a running copy is never half written.
put() {
  local src=$1 dst=$2 mode=$3 kind=${4:-copy}
  [ ! -d "$dst" ] || die "$dst is a folder; move it away first"
  tmp=$(mktemp "$dst.XXXXXX")
  if [ "$kind" = pocket ]; then
    printf '#!%s -p\n' "$script_bash" > "$tmp"
    sed "1d; /# BEGIN CHECKOUT TEST SEAM/,/# END CHECKOUT TEST SEAM/d; s/^POCKET_VERSION=.*/POCKET_VERSION=$version/" "$src" >> "$tmp"
  else
    cat -- "$src" > "$tmp"
  fi
  if [ ! -L "$dst" ] && [ -f "$dst" ] && cmp -s "$tmp" "$dst"; then
    rm -f "$tmp"; tmp=
    chmod "$mode" "$dst"; return 0
  fi
  chmod "$mode" "$tmp"
  mv -f "$tmp" "$dst"       # replaces a link itself, never the file it points to
  tmp=
  echo "installed $dst"
}

mkdir -p "$bin" "$share/lib"
# the library first, then pocket, then the wrapper, so nothing is installed before what it needs
while IFS= read -r f; do
  mkdir -p "$share/lib/$(dirname "$f")"
  put "$here/lib/$f" "$share/lib/${f#./}" 644
done < <(cd "$here/lib" && find . -type f)
mkdir -p "$share/assets"
put "$here/assets/shortcut-icon.png" "$share/assets/shortcut-icon.png" 644    # `pocket shortcut make` copies it out
put "$here/examples/tell-meow" "$tell_program" 755
put "$assembled" "$bin/pocket" 755 pocket
src=$(mktemp)
printf '%s\n' "$want" > "$src"
put "$src" "$wrap" 755
rm -f "$src"

# Append through a link, keeping the existing file's mode and bytes. A missing final newline needs a separator.
append_line() {
  local file=$1 line=$2 last prefix=
  if [ -s "$file" ]; then
    last=$(tail -c 1 "$file" && printf x)
    [ "$last" = $'\nx' ] || prefix=$'\n'
  fi
  (umask 077; printf '%s%s\n' "$prefix" "$line" >> "$file")
}

if [ "$setup_tell" = yes ]; then
  mkdir -p "$config_dir"
  for folder in ${queue_folders[@]+"${queue_folders[@]}"}; do
    if [ -f "$queues" ] && grep -Fqx -- "$folder" "$queues"; then continue; fi
    append_line "$queues" "$folder"
  done
  # Enable delivery only after the queue list and installed program are ready. Never overwrite an earlier backup.
  # One backup, before the first line is added, and none when nothing is added. tell_names goes first and tell_command
  # last, so delivery is still the last thing switched on.
  if { [ "$tell_active" = no ] || [ "$names_needed" = yes ]; } && [ -f "$config" ]; then
    tmp=$(mktemp "$config.bak.XXXXXX")
    cp -p "$config" "$tmp"
    tmp=
  fi
  [ "$names_needed" = no ] || append_line "$config" "tell_names=$tell_names_pattern"
  [ "$tell_active" = yes ] || append_line "$config" "tell_command=$tell_program"
  printf '%s\n' 'To check delivery, replace <session> with the <host>:<session> to tell and <id> with the id ask prints:' \
    '  echo true | pocket ask --item tell-test --who local:tell-test --why "check tell delivery" --when-done <session>' \
    '  pocket withdraw <id> --who local:tell-test' \
    '  pocket result <id>   # look for when-done: ran, exit 0'
elif [ -z "$tell_problem" ] && [ "$tell_active" = no ]; then
  echo 'To tell Cat Herder sessions, run ./install.sh --tell-meow <queue folder>'
fi
