#!/usr/bin/env bash
# Checkout-only helper: assembled_pocket <path to bin/pocket> prints the path of one file that holds pocket's whole source.
# A checkout's bin/pocket loads its parts from bin/pocket.d/ (a test that reads or cuts out the source's text needs them all); the
# joined file is built by bin/pocket.d/assemble.sh. A path with no bin/pocket.d beside it (a copy that is already one file, such as
# POCKET_UNDER_TEST or a mutant) is printed as it is. The joined file is mode 755 and sits outside the test's own temp folder, which
# some tests snapshot whole, in a root folder of the running user's own (mode 700; refused when it is a link, not a folder, or not
# theirs; POCKET_ASSEMBLED_ROOT names another, for the tests of this helper). It is built afresh on every call and a copy kept under
# its content's name is reused only when cmp says it equals the fresh one, so a stale or planted file is never read. A reused folder
# is touched, so the prune of folders older than a day leaves a copy in use alone. Callers end the call with || exit 1.
assembled_pocket() {
  local p=$1 root key dir tmp
  if [ ! -d "$p.d" ]; then printf '%s\n' "$p"; return 0; fi
  root=${POCKET_ASSEMBLED_ROOT:-/tmp/pocket-assembled-$(id -u)}
  if [ -L "$root" ] || { [ -e "$root" ] && [ ! -d "$root" ]; }; then echo "assembled_pocket: $root is a link or not a folder" >&2; return 1; fi
  mkdir -p "$root" 2>/dev/null
  if [ -L "$root" ] || [ ! -d "$root" ] || [ ! -O "$root" ]; then echo "assembled_pocket: $root is not a folder of this user's" >&2; return 1; fi
  chmod 700 "$root" || return 1
  tmp=$(mktemp "$root/new.XXXXXX") || return 1
  if ! bash "$p.d/assemble.sh" "$p" > "$tmp"; then
    rm -f "$tmp"; echo "assembled_pocket: cannot assemble $p" >&2; return 1
  fi
  key=$(cat "$p" "$p".d/* | cksum | tr ' ' '-')
  dir=$root/$key
  if [ -f "$dir/pocket" ] && [ ! -L "$dir/pocket" ] && [ -x "$dir/pocket" ] && cmp -s "$tmp" "$dir/pocket"; then
    rm -f "$tmp"
  else
    chmod 755 "$tmp"
    if ! { mkdir -p "$dir" && mv -f "$tmp" "$dir/pocket"; }; then rm -f "$tmp"; echo "assembled_pocket: cannot place the joined file" >&2; return 1; fi
  fi
  touch "$dir"
  find "$root" -mindepth 1 -maxdepth 1 -type d -mtime +1 -exec rm -rf {} + 2>/dev/null
  printf '%s\n' "$dir/pocket"
}
