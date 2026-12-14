# Review rules

These rules are for code review only. How to contribute is in `CONTRIBUTING.md`; what pocket does is in `README.md` and `docs/`.

## What counts as Important

- A command that runs without a tap, or one that differs from the command shown.
- A way past the never-queue list, the hash check, or the forced command on the phone's ssh key (`restrict,command=` in `authorized_keys`).
- A secret in the code, a log, a push or kept output.
- A lost or wrong run result.
- Anything hard to undo.

Everything else is a nit.

## Nits

Report at most five, the most useful ones, then give a count of the rest. None on style or naming.

## Skip

- What `make test` already checks.
- ShellCheck findings: the maintainer runs it before each release. The public repo's CI runs `make test`, CodeQL and the sign-off check.
- Generated files: the drawings, signed shortcuts and recorded baselines.

## Always check

- Each call to the push service or over ssh handles a timeout and a bad answer.
- Text from an agent or the phone is checked before it is shown, stored or run.
- `plugin/.claude-plugin/plugin.json` and `plugin/skills/pocket/SKILL.md` stay valid.
- A new verb or option has a test.
- `lib/config.sh` and `install.sh` still run on bash 3.2, as their headers say.

## Evidence

A claim about behaviour cites a file and line.
