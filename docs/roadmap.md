# Roadmap

Planned work, with the current safeguards noted where they affect the plan.

## End-to-end encryption

**Pushes are not end-to-end encrypted today.** `pocket push` sends to Pushover over HTTPS, but Pushover can read the title, message and link. Pushover is the tested channel; any other push service, or a `notify_command` of your own, would see the same text.

- **The plan:** encrypt a push on your computer so that only your device can read it, whatever service carries it.
- **Until then:** send summaries, nothing private, as [Notifications](notifications.md) says. The command text is never in a push.

## Tighter isolation

**A separate door account could provide stronger isolation, as [Where this holds](where-this-holds.md#where-its-heading) says.**

- **The ssh entry point now:** phone-only verbs need `--door` and a root-owned sshd within eight ancestors. Installed entry points use `bash -p`, and pocket never loads a library `POCKET_LIB` names.
- **The remaining limit:** The ancestry check also admits another ssh login as the same user and agents started over ssh, such as a headless `claude -p`. A separate OS user for the door could separate those callers from approvals.
