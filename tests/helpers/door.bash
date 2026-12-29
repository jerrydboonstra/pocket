#!/usr/bin/env bash
# Checkout-only process-table fixture. No real ssh daemon or user state is used by unit tests.
# Rows match ps's pid, ppid, numeric uid and command fields; "self" denotes the first ancestor.
# shellcheck disable=SC2154 # pocket, here and T are supplied by each calling test.
door_setup() {
  # An exported source tree has no .git; unit tests use a scratch checkout copy there.
  if [ ! -e "${pocket%/*}/../.git" ]; then
    mkdir -p "$T/checkout/bin" "$T/checkout/.git"
    # shellcheck source=tests/helpers/assembled.bash
    . "${BASH_SOURCE[0]%/*}/assembled.bash"
    cp "$(assembled_pocket "$pocket")" "$T/checkout/bin/pocket"
    cp -R "$here/../lib" "$T/checkout/lib"   # pocket loads the lib beside it
    # pocket reads only assets/shortcut-icon.png, beside the lib; the other assets stay out, since tests that snapshot $T read every file in it
    mkdir -p "$T/checkout/assets"
    cp "$here/../assets/shortcut-icon.png" "$T/checkout/assets/shortcut-icon.png"
    pocket=$T/checkout/bin/pocket
  fi
  export HOME=$1
  mkdir -p "$HOME/.local/share/pocket/lib"
  cp "$here/../lib/config.sh" "$HOME/.local/share/pocket/lib/config.sh"
  export POCKET_TEST_PROCESS_TABLE=$T/process-table
  printf 'self 1 0 sshd\n' > "$POCKET_TEST_PROCESS_TABLE"
}
