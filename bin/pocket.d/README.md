# bin/pocket.d

The source of `bin/pocket`, in parts. The installed pocket is still one file: `install.sh` joins the parts first, so the phone's door runs the same bytes as before and an update can't mix old and new parts.

- **`bin/pocket`** keeps the top, `version`, the door check and the dispatcher. Where a part was, it has one line that loads it from this folder, beside the script's real path. A missing, unreadable or broken part ends pocket with exit 2 and one line naming the file.
- **`queue.sh`**: the away flag, `where`, the run queue.
- **`deny.sh`**: the text checks and the never-queue list.
- **`push.sh`**: headlines, the secret check, push, notices, text clean-up.
- **`show.sh`**: `ask`, `show`, the card, `full`, `hash`, `text`, `copy`, `skip`.
- **`run.sh`**: `run`, `result` and the wait.
- **`when-done.sh`**, **`tap-log.sh`**, **`setup.sh`** (key add, shortcut make): one section each.
- **`lob.sh`**: the door verb `lob txt`, which stores text from the phone (off until the config key `lob` is on), the shell's `lob show|list|clear`, and the cleanup each arriving text runs.
- **`assemble.sh [bin/pocket]`** prints the joined file: each load line replaced by its part's exact bytes. It prints nothing and refuses when a part is missing, unreadable, empty or lacks its final newline, a part is named twice, or a part is named by no line.

To add a part, write `bin/pocket.d/<name>.sh` (whole lines, bash 3.2) and put one line `_pocket_part <name>.sh` in `bin/pocket` where it belongs. The first load line also holds the loader function `_pocket_part()` before its call; assemble.sh replaces a load line whole, so the installed file carries neither the function nor any load line. No file in `bin/`, `bin/pocket.d/` or `lib/` reaches 45,000 bytes (`tests/unit-parts.sh`). Tests that read the source's text take the joined file from `tests/helpers/assembled.bash`.
