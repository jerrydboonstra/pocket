# Contributing

Issues and pull requests are welcome.

- Keep a change small: one fix or one idea per pull request.
- Add no new dependencies. pocket is bash and uses ssh; writing the shortcut also needs python3, and sending with Pushover needs curl. The tests also need python3, curl and git.
- Run the tests before you open a pull request, from the root of this repo: `make test`. To see why one failed, run it alone with `bash tests/<name>.sh`.
- `tests/test.sh` starts a scratch sshd on your computer, and skips that part where it cannot.
- To report a bug or suggest something, open an issue and fill in the form.
- To report a security problem, see [SECURITY.md](SECURITY.md).

pocket is released under the Apache License 2.0 (`LICENSE` at the root of this repo).

## Sign off each commit (DCO)

By signing off a commit you certify the [Developer Certificate of Origin 1.1](https://developercertificate.org): you wrote the change, or have the right to send it, and it may be released under the Apache License 2.0.

- **Sign off:** `git commit -s` adds a `Signed-off-by: Your Name <you@example.com>` line.
- **Every commit:** each commit in a pull request needs the line (merge commits don't). A check on the pull request names those without it.
- **A missing line, before a review:** `git commit --amend -s` for the last commit, or `git rebase --signoff <base>` for all of yours, then `git push --force-with-lease`.
- **A missing line, after a review:** leave the commits as they are, start a new branch from the base, `git cherry-pick -s` your commits onto it and open a new pull request.
