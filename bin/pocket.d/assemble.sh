#!/usr/bin/env bash
# Prints the joined pocket: bin/pocket with each line that loads a part (one that ends in `_pocket_part NAME.sh`) replaced by that part's exact bytes, from
# the folder pocket.d beside it. The installed pocket is this output, so it is one file. It checks everything before it prints a byte, and refuses (exit 1,
# the reason on stderr, nothing on stdout) when a part is missing, unreadable, empty or lacks its final newline, when a line names no part's file or a part
# twice, or when a part in the folder is named by no line. Usage: assemble.sh [<path to bin/pocket>]. Bash 3.2 compatible.
set -u
pocket=${1:-$(cd -- "$(dirname -- "$0")" && pwd)/../pocket}
parts=${pocket}.d
die() { echo "assemble: $1" >&2; exit 1; }
[ -f "$pocket" ] && [ -r "$pocket" ] || die "$pocket is not a readable file"
re='(^|; )_pocket_part ([A-Za-z0-9._-]+\.sh)$'
named=' '
while IFS= read -r line || [ -n "$line" ]; do
  if [[ $line =~ $re ]]; then
    name=${BASH_REMATCH[2]}
    case $named in *" $name "*) die "$name is named twice in $pocket" ;; esac
    [ "$name" != assemble.sh ] || die "assemble.sh is not a part"
    f=$parts/$name
    [ -f "$f" ] || die "the part $f is missing"
    [ -r "$f" ] || die "the part $f is not readable"
    [ -s "$f" ] || die "the part $f is empty"
    [ -z "$(tail -c 1 "$f")" ] || die "the part $f does not end with a newline"
    named="$named$name "
  fi
done < "$pocket"
if [ -d "$parts" ]; then
  for f in "$parts"/*.sh; do
    [ -e "$f" ] || continue
    name=${f##*/}
    [ "$name" != assemble.sh ] || continue
    case $named in *" $name "*) ;; *) die "the part $f is named by no line of $pocket" ;; esac
  done
fi
while IFS= read -r line || [ -n "$line" ]; do
  if [[ $line =~ $re ]]; then cat -- "$parts/${BASH_REMATCH[2]}" || exit 1
  else printf '%s\n' "$line"
  fi
done < "$pocket"
