#!/usr/bin/env bash
# Installs pocket for this user: bin/pocket (with this folder's VERSION written in) to ~/.local/bin/pocket, lib/ to ~/.local/share/pocket/lib/ (pocket finds it
# there), the shortcut's icon to ~/.local/share/pocket/assets/, and ~/.local/bin/phone as a two-line wrapper that runs pocket.
# Older ssh key lines need pocket key add to add --door. A phone that is not this wrapper is left alone unless --force.
# Safe to run again: a file that is already right is not touched. Bash 3.2 compatible. Usage: ./install.sh [--force]
set -eu
die() { echo "install: $1" >&2; exit 1; }

force=no
case $# in
  0) ;;
  1) [ "$1" = --force ] || die "unknown argument: $1 (the only one is --force)"; force=yes ;;
  *) die "the only argument is --force" ;;
esac
here=$(cd "$(dirname "$0")" && pwd)
bin=$HOME/.local/bin
share=$HOME/.local/share/pocket
wrap=$bin/phone
script_bash=/opt/homebrew/bin/bash; [ -x "$script_bash" ] || script_bash=$(command -v bash)
[ ! -e "$(command -v bash).no-homebrew" ] || script_bash=$(command -v bash)   # tests/helpers/suite.sh, under an old bash
old=$(printf '#!/usr/bin/env bash\nexec %q "$@"' "$bin/pocket")
want=$(printf '#!%s -p\nexec %q "$@"' "$script_bash" "$bin/pocket")

# all the refusals come before the first write
[ -f "$here/bin/pocket" ] && [ -f "$here/lib/config.sh" ] && [ -f "$here/assets/shortcut-icon.png" ] && [ -f "$here/VERSION" ] ||
  die "run this from pocket's own folder"
version=$(cat "$here/VERSION")
case $version in ''|*[!0-9.]*) die "VERSION is not a version number" ;; esac
[ ! -d "$wrap" ] || die "$wrap is a folder; move it away first"
if [ -e "$wrap" ] || [ -L "$wrap" ]; then
  got=$(cat -- "$wrap" 2>/dev/null) || got=
  if [ -L "$wrap" ] || { [ "$got" != "$want" ] && [ "$got" != "$old" ]; }; then
    [ $force = yes ] || die "$wrap is there and is not pocket's wrapper; run ./install.sh --force to replace it"
  fi
fi

tmp=
trap '[ -z "$tmp" ] || rm -f "$tmp"' EXIT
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
put "$here/bin/pocket" "$bin/pocket" 755 pocket
src=$(mktemp)
printf '%s\n' "$want" > "$src"
put "$src" "$wrap" 755
rm -f "$src"
