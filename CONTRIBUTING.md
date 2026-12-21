# Contributing

Issues and pull requests are welcome.

- **Pick up an issue:** ones marked `help wanted` are open to anyone. Say so on the issue before you start, unless it's already assigned to you.
- **Want to do it differently?** Say so on the issue first. Once we agree, the issue is updated, so it always shows the current plan. Extra work gets its own issue.
- Keep a change small: one fix or one idea per pull request.
- **Two pull requests that change the same files:** build the later one on top of the earlier one's branch, and say so in its description. Once the earlier one merges, rebase the later one on `main` and tap **Re-request review**.
- **Before a release:** reviewed pull requests that are ready merge before we start the next release. The release's own changes are rebased on them, and we resolve any conflict on our side.
- **Work in progress:** open it as a draft pull request, and mark it ready for review once the tests pass.
- Add no new dependencies. pocket is bash and uses ssh; writing the shortcut also needs python3, and sending with Pushover needs curl. The tests also need python3, curl and git.
- pocket runs on macOS's own bash 3.2 as well as bash 5.
- Run the tests before you open a pull request, from the root of this repo: `make test`. To see why one failed, run it alone with `bash tests/<name>.sh`.
- Add a test for each change in behavior, and see it fail before your change. Paste the failing line in the pull request.
- After addressing review feedback, tap **Re-request review** on the pull request.
- **When `main` moves:** rebase on `main` and push with `--force-with-lease`, before or after a review. A push clears an earlier approval, and the new head gets a fresh review.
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
