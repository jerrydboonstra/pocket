#!/usr/bin/env bash
# Checkout-only test helper: refp <name> rewrites a queued entry's stored fingerprint to match its edited text, so a test can
# reach the checks behind the fingerprint. Defined here once and sourced by the tests that edit an entry on disk. Reads $T.
# shellcheck disable=SC2154 # T is set by each calling test before refp is called.
refp() { chmod u+w "$T/state/run/$1.meta"; { printf 'text %s\n' "$({ shasum -a 256 2>/dev/null || sha256sum; } < "$T/state/run/$1.cmd" | cut -d' ' -f1)"; sed 1d "$T/state/run/$1.meta"; } > "$T/meta.refp"; cat "$T/meta.refp" > "$T/state/run/$1.meta"; }
