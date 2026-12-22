# Example tell programs

Pocket's optional [tell-meow](tell-meow) program sends `--when-done` messages to Cat Herder sessions. Pocket does not install or run it by default.

## Setup

1. Make sure Cat Herder's `meow` is on the account's `PATH`.
2. Copy `tell-meow` somewhere in your account's home and make it executable. Set `tell_command` in `~/.config/pocket/config` to its absolute path, for example `tell_command=/home/you/.local/bin/tell-meow`.
3. Create `~/.config/pocket/tell-queues` with one absolute queue folder path per line. Spaces in paths are allowed. Blank lines and lines starting with `#` are skipped.
4. With `pocket ask --when-done`, name the recipient as `<host>:<session>`, a Cat Herder role, or `owner`.

The program tries the listed folders in order and stops when `meow tell` exits 0. It uses `-` as the item and `local:pocket` as the sender, so the tell rings the session without writing a record to its queue. Delivery is best effort. Meow can exit 0 when a session has a dialog open, leaving no recorded tell to resend.

If no folder succeeds, or the list is missing or empty, the program reports that the session was rung nowhere and exits 1. Pocket records the tell's exit code (see [the reference](../docs/reference.md)).
