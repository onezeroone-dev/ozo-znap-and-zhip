# OZO Znap and Zhip: onboarding plan (variant 1)

Author: Linny (Senior Server Engineer), 2026-12-04. Status: draft, awaiting the
human's approval.

Scope: get the team from "never seen it" to "understood, reviewed, documented
and tested". This plan does not fix bugs. Fixes follow in their own plan once
the human has read the review, because several touch backup retention on live
systems and need care.

## 1. Read and understand (M1)

Done in a first pass on 2026-12-04; results in `../KNOWLEDGE.md`.

1. Read `README.md`, `ozo-znap-and-zhip.sh`, the spec, the cron file, the
   example config, `ozo-rpmbuild.sh`, `CHANGELOG.md`, `LICENSE`. Done.
2. Compare the spec with `ozo-rpmbuild/SPECS/ozo-znap-and-zhip.spec`. Done:
   identical.
3. Still to do: read zfs-receive(8), zfs-list(8), zfs-send(8) and zfs-allow(8)
   on openzfs.github.io to settle the `-e` naming, default sort order and
   delegation questions (see KNOWLEDGE.md hypotheses).
4. Ask the human the open questions in `../STATUS.md` (zvols only or
   filesystems too; time zone; live deployments whose target may be filling).

Exit: KNOWLEDGE.md has no open hypotheses that M2 depends on.

## 2. Initial code review (M2), by Linny

### 2.1 Method

Run on a Linux machine chosen with the human (section 4.3), never on a
production backup target.

- `shellcheck -s bash ozo-znap-and-zhip.sh` and `shellcheck -s bash ozo-rpmbuild.sh`.
- `rpmlint ozo-znap-and-zhip.spec`, then build in a throwaway AlmaLinux 9 and 10
  environment and `rpmlint` the binary RPM.
- Read for: error handling and exit codes; restore path; scheduling (cron vs a
  systemd timer, locking, overlap); logging (what reaches the journal, levels);
  retention logic; idempotence (running twice in a row); first-run behaviour;
  quoting and word splitting; FHS and packaging policy (dependencies,
  directory ownership, `%license`, macros, SPDX licence tag).

### 2.2 Output

A review in this repo's `agents-documentation/` (a reviews file or a KNOWLEDGE
section, whichever the consultant prefers), each finding with file and line,
what's wrong, why, and the fix, grouped **must fix**, **should fix**,
**consider**.

### 2.3 Preliminary findings from reading (to confirm in M2)

**Must fix**

- Target retention never works: wrong dataset listed (line 295) and parent
  dataset counted (line 185). The target pool will fill.
- Numeric comparisons done as strings (lines 265, 292).
- Failures are invisible: `ozo-program-loop` returns no status, and the
  `> /dev/null 2&>1` typo (line 375) discards errors into a file named `1`.
  Cron and any monitoring always see success.
- Source pruning destroys as `${USER}` instead of `${SUSER}` (line 271).
- No documented or tested restore path. A backup that has never been restored
  is a hope, not a backup.
- No automated tests (see section 4).

**Should fix**

- Job variables leak between config files; `SSHPORT` unvalidated.
- Several log messages never emitted; `MESSAGES` typo; invalid level `error`.
- No `flock` against overlapping runs.
- `SSNAPLAST` chosen without `-s creation`.
- Spec: `Requires` lacks `zfs`, `openssh-clients`, `util-linux` (`logger`),
  `cronie` and `which`; `/etc/ozo-znap-and-zhip.conf.d` not owned (`%dir`);
  no `%license`; `License: GPL` should be an SPDX identifier (GPL-2.0-only or
  -or-later, Lawra to confirm); hard-coded paths instead of `%{_sbindir}`,
  `%{_sysconfdir}`.
- `ozo-rpmbuild.sh`: no shebang; `OSRELE` hard-coded to 10; `[[ -f "$SPECPATH/" ]]`
  can never be true.
- README SSH steps are wrong in order and syntax.

**Consider**

- A systemd service and timer (with `Persistent=true`; a timer never starts the service again while it is still running, which gives a
  single-instance guarantee without `flock`) instead of cron.
- Creating a zvol on a production source is surprising for a backup tool;
  make it opt-in.
- `Europe/London` hard-coded in snapshot names; UTC is clearer.
- Holds (`zfs hold`) on the last common snapshot so pruning can never break
  the incremental chain.
- Scrub and capacity alerting on the target pool are out of scope for the
  script but belong in its README as operational advice.

### 2.4 Security, for PaulBlart

Root on the target holds an unrestricted key into root on every source, so a
compromise of the backup target is root on every production host. Ask
PaulBlart to threat-model this and the alternatives: a dedicated source user
with `zfs allow` delegation (snapshot, send, destroy, hold), an
`authorized_keys` entry with `restrict`, `from=` and a forced command that
validates `SSH_ORIGINAL_COMMAND`; and receiving with `-u` and property
overrides so a compromised source can't set `mountpoint` on the target. He
also reviews that config files are `source`d as root.

## 3. Comments and documentation pass with Commela (M3)

After M2, so the docs describe intended behaviour, not bugs.

- Commela reviews comments in the script against the OZO house style
  (existing function header blocks are a good start; several "Arguments"
  blocks are empty, for example `ozo-szhip`).
- README: fix the SSH section; add a **Restore** section (list snapshots on
  the target, `zfs clone` a snapshot to inspect, or `zfs send | ssh zfs recv`
  back to a source) and a **Monitoring** section (journal tag, exit code);
  explain what `SHISTORY` and `DHISTORY` mean in time at the default schedule;
  add the test command from M4; add the credits section from
  `agents-documentation/README.md` Contributors.
- Lawra checks the spec's licence tag against LICENSE and the README credits
  wording.

## 4. Automated test suite (M4): CRITICAL, missing today

The global testing standard makes a missing suite a critical finding.
Proposal:

### 4.1 Unit tests (run on any Linux dev machine, no ZFS, no network)

- **Bats** (`bats-core`, with `bats-support` and `bats-assert`) plus
  **`shellcheck`** as a test step.
- Stubs on a prepended `PATH`: `zfs`, `ssh`, `logger`, `which`, `date`. Each
  stub records its arguments to a file and returns canned output, so a test can
  assert "pruning destroyed exactly these snapshots on the target" or "a failed
  send makes the script exit 1".
- Small, backwards-compatible testability changes, made in the fix plan:
  let `CONFDIR` be overridden by environment for tests (default unchanged),
  and wrap the main block in a `main` function run only when the file is
  executed, so Bats can `source` the functions.
- First tests to write (each fails on today's code): target pruning chooses
  the received dataset; retention with 10 snapshots and `SHISTORY=3` destroys 7;
  a failed `zfs recv` gives exit status 1 and an `err` log line; job variables
  don't leak between two configs.

### 4.2 Package tests

Build the RPM and run install, upgrade (from the 1.0.0 RPM in `ozo-rpmbuild`)
and remove in throwaway AlmaLinux 9 and 10 containers or VMs; `rpmlint` the
spec and the built RPM; check that a modified cron file survives upgrade.

### 4.3 Integration and restore tests (separate, run only when asked)

In a throwaway AlmaLinux VM with OpenZFS (file-backed pools via `truncate` are
enough): a "source" pool and a "target" pool, SSH to localhost with a test
key. Run the script for several cycles; assert the target has the expected
snapshots and retention; then **restore**: clone a received snapshot and
compare checksums with the source at that snapshot. Never against the human's
real pools.

Where to run (the human chooses): a throwaway VM on the workstation's
Hyper-V; a container (Podman or Docker, not installed today) for unit and
package tests only, since ZFS needs a kernel module; or WSL Debian 13 with
`apt install bats shellcheck` for unit tests only.

The test command goes in the README and in KNOWLEDGE.md once it exists.

### 4.4 Contesta

Once the suite is meant to be complete, Contesta runs and audits it (standing
practice under the testing standard); until then Linny runs it.

## Teammates

- **PaulBlart**: section 2.4, root-to-root SSH and received properties.
- **Commela**: section 3.
- **Lawra**: licence tag and credits (section 3).
- **Contesta**: section 4.4, once the suite is complete.
