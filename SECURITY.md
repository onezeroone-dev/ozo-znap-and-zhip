# Security policy

## Supported versions
Only the latest release of OZO Znap and Zhip gets security fixes. Versions before 2.0.0 have known security problems that 2.0.0 fixes; see the [change log](CHANGELOG.md).

## Reporting a vulnerability
Please report security problems privately, not in a public issue:

- **Preferred:** use GitHub's private vulnerability reporting: on this repository's **Security** tab, select **Report a vulnerability**.
- **Or by email:** alievertz@onezeroone.dev.

Say which release you used, what you found and how to reproduce it. This is a one-person project maintained in spare time: reports are read and answered as soon as possible, but there's no guaranteed response time, and fixes come with no warranty (see [License](README.md#license)).

## Setting it up safely
The script runs as `root` on the backup target, and the target's SSH key logs in to every source. The README explains how to limit that key with `restrict` and `from=` options, check each source's host key, keep the configuration files private to `root`, and set a quota for each source: see [Set up SSH](README.md#set-up-ssh) and [Monitoring](README.md#monitoring). The recommended setup logs in to each source as an unprivileged user with ZFS delegation and a forced command, so the key can only snapshot, send and prune the zvols it backs up: see [Use an unprivileged user on the source](README.md#use-an-unprivileged-user-on-the-source).
