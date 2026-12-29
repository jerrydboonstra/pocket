# Example tell programs

Pocket's optional [tell-meow](tell-meow) program sends `--when-done` messages to Cat Herder sessions. The installer copies it to `~/.local/share/pocket/tell-meow`. Delivery starts when `tell_command` names it.

## Setup

1. Cat Herder's `meow` must be on Pocket's delivery PATH (`/opt/homebrew/bin`, `/opt/homebrew/sbin`, `/usr/local/bin`, `/usr/bin`, `/bin`, `/usr/sbin`, `/sbin` or `~/.local/bin`), so link it into `~/.local/bin` if it lives elsewhere.
2. From the Pocket checkout, run `./install.sh --tell-meow <queue folder>` with one or more queue folders, quoting paths that contain spaces. The installer adds their absolute paths to `~/.config/pocket/tell-queues` and sets `tell_names` and `tell_command` in `~/.config/pocket/config`: `tell_command` names the installed program, and `tell_names` makes `ask` refuse a name the program can't use. If your queue list is already set up, you can omit the folders.
3. With `pocket ask --when-done`, name the recipient as `<host>:<session>`, a Cat Herder role, or `owner`. The installer prints the steps to check delivery by hand.

Before adding the `tell_names` or `tell_command` line to an existing config, the installer copies the old file beside itself as `~/.config/pocket/config.bak.XXXXXX`, with a unique suffix.

To turn it off, delete the `tell_command` line and the `tell_names` line in `~/.config/pocket/config`: left behind, `tell_names` still refuses names when tells go to `tells.log`.

The queue list has one absolute folder path per line. Spaces in paths are allowed. Blank lines and lines starting with `#` are skipped.

Pocket does not pass `SSH_AUTH_SOCK` to tell-meow, so a queue reached over ssh needs a key ssh can use without the ssh agent.

The program tries the listed folders in order and stops when `meow tell` exits 0. It uses `-` as the item and `local:pocket` as the sender, so the tell rings the session without writing a record to its queue. Delivery is best effort. Meow can exit 0 when a session has a dialog open, leaving no recorded tell to resend.

If no folder succeeds, or the list is missing or empty, the program reports that the session was rung nowhere and exits 1. Pocket records the tell's exit code (see [the reference](../docs/reference.md)).
