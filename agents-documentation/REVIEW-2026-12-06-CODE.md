# Code review: ozo-znap-and-zhip (2026-12-06, M2)

Reviewer: Linny. Branch `development`, reviewed at `5b333b2` (version 1.0.0)
and fixed in the same cycle (D2), giving version 1.0.1.

Line numbers: **"1.0.0 line N"** is `ozo-znap-and-zhip.sh` (or the named file)
as of `5b333b2`; **"now N"** is the 1.0.1 file in this cycle's working tree.

Status labels: **fixed** (with the test that proves it), **deferred** (why),
**rejected** (why). Tests named "(1.0.0 bug)" were run against the 1.0.0 code
and failed there (see "Evidence" at the end).

## Method

- `shellcheck` 0.10.0 on both scripts (lab VMs).
- `rpmlint` 2.8.0 on the spec, then built the 1.0.0 and 1.0.1 RPMs on
  `ozo-lab-alma10` (AlmaLinux 10.3) and linted the binary and source RPMs.
  1.0.1 was built **by `ozo-rpmbuild.sh` itself** from a tree with no `.git`,
  with `OZO_RPMBUILD_TOPDIR` pointing at a scratch tree and a PATH wrapper
  that turns `rpm --addsign` into a no-op (nothing signed; the script is
  unchanged for the build host).
- RPM install 1.0.0, upgrade to 1.0.1 (with a modified cron file and an
  operator config), remove, fresh install, remove: on `ozo-lab-alma10`, then
  cleaned up. Done by hand in this review; scripted since the test audit as
  `tests/package/install-upgrade-remove.sh` (33 checks, see Evidence).
- Real ZFS experiments between `ozo-lab-debian13` (ZFS 2.3.9) and
  `ozo-lab-alma10` (ZFS 2.2.12), both directions, on throwaway
  `ozotest-zz-*` pools (destroyed afterwards).
- Read for error handling, restore path, scheduling, logging, retention,
  idempotence, first run, quoting, FHS and packaging policy.

## shellcheck and rpmlint results

- **1.0.0** `ozo-znap-and-zhip.sh`: fails (SC2261/SC2210 line 375 redirect,
  SC2045 line 315 `ls` loop, SC2086 unquoted expansions throughout, SC2155,
  SC2046 and others). `ozo-rpmbuild.sh`: fails (SC2148 no shebang, SC2086).
  **Now:** both pass with no findings (two `SC2153` infos silenced with a
  reason, now 512 and 522: `SHISTORY`/`DHISTORY` come from the sourced file).
- **1.0.0 spec:** 0 errors, 3 warnings (`no-%build-section`,
  `no-%check-section`, `invalid-url Source0`); `License: GPL` filtered.
  **1.0.0 RPM:** 6 errors, 6 warnings (`description-line-too-long`,
  `missing-dependency-to-crontabs`, `invalid-license GPL`, `no-url-tag`,
  `no-documentation`, `non-conffile-in-etc`, plus the ones below).
- **1.0.1 spec:** 0 errors, 2 warnings (`no-%check-section`, `invalid-url
  Source0`). **1.0.1 RPM:** 6 errors, 1 warning, all accepted or for others:
  - `non-standard-executable-perm`/`non-readable` `/usr/sbin/ozo-znap-and-zhip.sh 700`
    and `non-standard-dir-perm /etc/ozo-znap-and-zhip.conf.d 750`: deliberate
    (root-only tool; configs are code). Accepted.
  - `spelling-error zfs` (x2): false positive. Accepted.
  - `incorrect-fsf-address` in `LICENSE`: the GPL text carries the FSF's old
    postal address. **For Lawra** (replace with the current text from gnu.org?).
  - `no-manual-page-for-binary`: consider (below).

## Must fix

1. **Target retention never works, and could destroy the wrong dataset's
   snapshots.** 1.0.0 lines 185 and 295: counts `DZPOOL/DZFOLDER` (the parent,
   always 0) and lists/destroys `SZPOOL/SZVOL` *on the target*, an unrelated
   local dataset if the pools share a name (PaulBlart ZZ-3). **Confirmed**
   (code and unit tests). **Fixed:** now `ozo-prune-snapshots` (443–504) works on
   `DRECEIVED` = `DZPOOL/SHOSTFQDN/<last element of SZVOL>` only, and checks
   each name starts with `DATASET@` before destroying (now 481). Tests:
   "target retention prunes the received zvol to DHISTORY (1.0.0 bug)",
   "target retention never touches a local dataset with the source's name
   (ZZ-3)". Upgrade warning in CHANGELOG and README (D3).
2. **Counts compared as strings.** 1.0.0 lines 265, 292 (`[[ "$A" > "$B" ]]`):
   `"11" > "3"` is false. **Confirmed. Fixed:** arithmetic with `10#` (now
   470, 475). Test: "source retention compares numbers, not strings (1.0.0 bug)".
3. **Failures invisible; exit status always 0.** 1.0.0 line 375
   `> /dev/null 2&>1` (writes all output to a file named `1` in the working
   directory and passes `2` as an argument: **Verified** by PaulBlart and by the
   unit test), `ozo-program-loop` has no `return` (line 365), `MESSAGES` typo
   (379), level `error` (165), seven messages never logged (162, 212, 217, 275,
   302, 373, 383) (ZZ-4). **Confirmed. Fixed:** loop returns its status, command
   output piped to `logger` at `local0.notice` (now 677), every message logged,
   exit 1 on any failure. Tests: "a failed receive exits 1 and logs at err",
   "zfs error output reaches the system log, and no file named 1 is written",
   "an unreachable source exits 1", "running as a user other than root exits 1",
   "a missing setting is logged by name", "a successful run ... logs the start".
4. **Source pruning destroys as `${USER}`, not `${SUSER}`.** 1.0.0 line 271.
   **Confirmed. Fixed** (all SSH goes through `ozo-ssh`, now 35–41). Test:
   "source snapshots are destroyed as SUSER, not USER (1.0.0 bug)".
5. **New: one failed transfer breaks every later run.** 1.0.0 line 230 takes the
   newest source snapshot as the incremental base. If a ship fails after the
   snapshot is taken, or anyone else snapshots the source, the base isn't on
   the target and every later `zfs recv` fails, for ever (and, with finding 3,
   silently). **Confirmed** by unit tests. **Fixed:** the base is the newest
   source snapshot whose GUID the target also has (`ozo-find-common-snapshot`,
   now 341); none in common is a clear error naming the repair. Tests: "after a
   failed ship the next run recovers (1.0.0 bug)", "a manual snapshot on the
   source doesn't break the next incremental (1.0.0 bug)", "no snapshot in
   common: exit 1 with a clear error"; integration "a failed run is followed by
   a run that recovers".
6. **New: an existing source with snapshots never gets its first full copy.**
   1.0.0 lines 196–218 decide on the *source* snapshot count, so a dataset that
   already has any snapshot skips `@origin` and every incremental fails, though
   the README promises it handles existing filesystems. **Confirmed. Fixed:**
   `ozo-verify-origin` (now 371) decides on whether the *target* copy exists,
   and reuses an existing `@origin` or creates it. Test: "a source with
   snapshots but no copy on the target gets a full @origin send (1.0.0 bug)".
7. **A compromised source can mount its stream over the target's system
   directories** (PaulBlart ZZ-1, High). **Confirmed in the lab:** 1.0.0's
   `zfs recv -ev` of a filesystem stream sent with `-p` and
   `mountpoint=/var/tmp/ozotest-zz-evil2` mounted it there read-write on the
   target (ZFS 2.3.9). **Fixed:** `zfs recv -u -e -v -x mountpoint -x canmount
   -x sharenfs -x sharesmb -o readonly=on` (now 291); new parents created with
   `canmount=off mountpoint=none` (now 207). **Verified** on ZFS 2.2.12 and
   2.3.9, full and incremental, zvol and filesystem: exit 0; for zvols each
   `-x` of a filesystem-only property prints a harmless "does not apply to
   datasets of this type" warning. An incremental into a dataset received by
   1.0.0 works. Tests: unit "receive never mounts and overrides ..." and "a new
   target parent dataset is created unmountable"; integration "a hostile source
   can't mount a filesystem stream on the target (ZZ-1)" and "an upgrade
   carries on a chain received by 1.0.0's plain zfs recv -ev". Not done: refusing
   a stream whose type isn't `volume` (filesystems may be a legitimate use; open
   question below).
8. **No restore path tested.** **Partly fixed:** integration tests now restore
   by `zfs clone` and by `zfs send` back to the source, and compare SHA-256 with
   the source data at snapshot time. **Deferred to Commela (M3):** a README
   Restore section (see "For Commela").
9. **No automated tests.** **Fixed:** `tests/unit` (71 tests, stubs only),
   `tests/integration` (6 tests, real ZFS) and `tests/package` (RPM install,
   upgrade from 1.0.0, remove; 33 checks), commands in README and
   KNOWLEDGE.md. (Counts as of 2026-12-06, after Contesta's test audit; this
   review first had 47 unit and 5 integration tests.)

## Should fix

1. **Job variables leak between configs; `SSHPORT` unvalidated and with no
   default** (1.0.0 315–319; a config without `SSHPORT` ran `ssh -p user@host`
   and failed). **Fixed:** `ozo-reset-job-variables` before each file (now 596),
   `SSHPORT` defaults to 22 (now 634). Tests: "job variables don't leak ...",
   "a configuration without SSHPORT uses port 22".
2. **Configs sourced as root without checks; `ls` loop; undefined `CONF_DIR`**
   (1.0.0 315–318; ZZ-5). **Fixed:** glob with `nullglob`, owner-root and
   not group/other-writable check on the directory and each file (now 49–76),
   spec owns the directory as `0750`. Tests: "a configuration writable by
   others is refused", "a configuration not owned by root is refused".
   **Behaviour change** flagged in CHANGELOG.
3. **Config values reach a root shell on the source unvalidated** (ZZ-6;
   1.0.0 103, 109, 132, 159, 230, 268, 271). **Confirmed:** the unit test
   with `SZVOL='vol;touch pwned'` really ran `touch pwned` through 1.0.0 (the
   fake `ssh`, like the real one, hands a joined string to a shell). **Fixed:**
   strict patterns (`ozo-validate-values`, now 84–160), quoted expansions,
   `--` before the destination. Tests: three ZZ-6 tests.
4. **No lock** (ZZ-7). **Fixed:** `flock -n` on `/run/ozo-znap-and-zhip.lock`
   (now 665–675). Tests: "a second run while another holds the lock exits 1",
   "the lock is released when a run ends".
5. **`SSNAPLAST` without `-s creation`.** The hypothesis that `@origin` sorts
   after host-named snapshots is **rejected**: default order is creation order
   (Verified, ZFS 2.3.9). Lists now use `-s createtxg -d 1` anyway (createtxg is
   exact where `creation` has one-second resolution). Fixed.
6. **Validation creates `DZPOOL/DZFOLDER` before checking `zfs` exists**
   (1.0.0 50–86) and relies on `which`, which minimal EL installs lack; only the
   first SSH call had `BatchMode=yes`, so the others could wait for a password.
   **Fixed:** checks reordered, `command -v`, `BatchMode=yes` on every call.
7. **`SHISTORY`/`DHISTORY` of 0** would destroy every snapshot including the
   incremental base. **Fixed:** must be ≥ 1. Test included.
8. **Spec** (`ozo-znap-and-zhip.spec`): `Requires: bash` only; conf dir unowned;
   no `%license`; `License: GPL`; hard-coded paths; no `URL`; overlong
   description line. **Fixed:** `License: GPL-2.0-only`, `URL`, real `Requires`
   (`bash coreutils cronie crontabs openssh-clients zfs /usr/bin/flock
   /usr/bin/logger`), `%license LICENSE`, `%doc README.md CHANGELOG.md`,
   `%dir %attr(0750,root,root)`, example as `%config(noreplace)`, `%{_sbindir}`
   and `%{_sysconfdir}` with `install`, empty `%build`, `%changelog` entry.
   Upgrade from 1.0.0 keeps a modified cron file and operator configs
   (Verified).
9. **`ozo-rpmbuild.sh`**: no shebang; `OSRELE` hard-coded to 10;
   `[[ -f "$SPECPATH/" ]]` never true (line 39); predictable
   `/var/tmp/<name>-<version>` (C-1); failures ignored and exit 0; relied on
   `~/.rpmmacros` having `_topdir /srv/rpmbuild`. **Fixed:** shebang,
   `set -euo pipefail`, `OSRELE` and the dist tag from `rpm -E` at run time,
   `mktemp -d` with a cleanup trap, works from any directory and from an
   extracted tarball with no `.git`, `--define "_topdir ..."` so it always
   builds in the tree it filled, exit non-zero at the first failure. The
   tarball now also carries `LICENSE`, `README.md`, `CHANGELOG.md` (the spec
   needs them). PaulBlart's `git archive` suggestion is **rejected**: the
   human builds from an extracted release tarball with no `.git`.
   `OZO_RPMBUILD_TOPDIR` (default `/srv/rpmbuild`) is a test seam. Tests:
   `tests/unit/ozo-rpmbuild.bats` (9). **Unverified on the real build hosts.**
10. **README SSH steps wrong in order and syntax.** **Deferred to Commela (M3)**
    with ZZ-2's `restrict,from=` advice.
11. **New: the syslog tag has spaces, so journald files messages under
    `logger`.** `journalctl -t "OZO Znap and Zhip"` finds nothing (Verified on
    EL10); messages read `logger[pid]: OZO Znap and Zhip: ...`. **Deferred:**
    changing the tag would change what operators already grep for. For the
    human: adopt `ozo-znap-and-zhip` as the tag in a later minor release?

## Consider

1. **systemd service and timer instead of cron.** Deferred: the cron schedule
   must keep working; `flock` covers overlap. A timer could be offered opt-in in
   a minor release.
2. **Zvol creation on the source opt-in.** Rejected for this cycle: the
   default must keep working (brief).
3. **`Europe/London` in names.** Kept. A UTC opt-in would be a minor release.
4. **`zfs hold` on the incremental base.** Deferred: pruning now never removes
   the base by construction; a hold would also protect against manual
   `zfs destroy`. Small, compatible; next cycle?
5. **Scrub, SMART and capacity alerting, and a `quota` per source on the
   target** (ZZ-7). Docs: for Commela.
6. **Refuse a received dataset whose type isn't `volume`.** Needs the human's
   answer on whether filesystems are in scope.
7. **Manual page; `%check` running `bats tests/unit`** (bats isn't in EL base
   repos, so `%check` would need EPEL at build time). Later.
8. **`KEY=value` parser instead of `source`** (ZZ-5 design). For the human.
9. **Pruning only touches this script's own snapshots** (`@origin`,
   `@<SHOSTFQDN>-YYYYmmdd-HHMMSS`). This is my reading of "fixed as
   documented" (D3): the README's "number of snapshots to keep" can't safely
   mean another tool's snapshots. **For the human to confirm.**

## Security design changes for the human (not done)

- **ZZ-2: dedicated unprivileged source user.** Proposal: on each source, a
  `zfsbackup` user with `zfs allow zfsbackup snapshot,send,hold,destroy,mount
  <pool>/<zvol>` (plus `create,volsize,compression,dedup,volblocksize` on the
  pool only if zvol creation is kept), and in its `authorized_keys`
  `restrict,from="<target>",command="/usr/libexec/ozo-znap-and-zhip/guard"`.
  The guard allows only `true`, `command -v zfs`, `zfs list ... <dataset>`,
  `zfs snapshot <dataset>@<name>`, `zfs send [-p] [-i <dataset>@x] <dataset>@y`
  and `zfs destroy <dataset>@<name>` (never the dataset itself, because
  delegated `destroy` allows that too). Compatible if `SUSER=root` keeps
  working and the guard ships as an opt-in source-side subpackage. Note:
  `zfs send -p` as a non-root delegated user needs `send` plus the property
  permissions; test before committing to it.
- **ZZ-5 design:** parse `KEY=value` instead of `source` (above).
- **ZZ-7:** host-key pinning with `UserKnownHostsFile` and
  `StrictHostKeyChecking=yes` as an opt-in setting.

## Open questions for the human

1. Zvols only, or ZFS filesystems too? (Decides Consider 6 and README wording.)
2. Confirm Consider 9 (only this script's snapshots are pruned).
3. Received datasets are now `readonly=on` and never auto-mounted. Fine as the
   default? (Restores work by clone, which is writable.)
4. The syslog tag (Should fix 11).

## Outside this repo (not changed)

- `~/Git/Orchestrator/ozo-rpmbuild/SPECS/ozo-znap-and-zhip.spec` is the 1.0.0
  spec; it must be replaced with this one when 1.0.1 is released.

## Evidence

Counts updated 2026-12-06 after Contesta's test audit
([REVIEW-2026-12-06-TESTS.md](REVIEW-2026-12-06-TESTS.md)); the review's own
first run was 47 unit and 5 integration tests.

- Unit suite: 71/71 pass on `ozo-lab-alma10` and `ozo-lab-debian13`
  (`bats tests/unit`, exit 0): 57 script tests, 11 `ozo-rpmbuild.sh` tests,
  3 shellcheck tests.
- The 57 script tests against the 1.0.0 script (only change: `CONFDIR`
  overridable by the environment so the tests can reach it): 50 fail; the 7
  that pass are the 4 backwards-compatibility tests (zvol creation, `@origin`
  then host-named Europe/London snapshots, an incremental chain, carrying on
  from an existing chain), "a history with a leading zero is read as
  decimal", "valid settings in the documented forms are accepted" and "the
  lock is released".
- Integration suite: 6/6 pass on `ozo-lab-alma10` (target, ZFS 2.2.12) pulling
  from `ozo-lab-debian13` (source, ZFS 2.3.9):
  `OZO_ZZ_INTEGRATION=1 bats tests/integration`, exit 0.
- Package test: 33/33 checks pass on `ozo-lab-alma10` (EL10):
  `OZO_ZZ_PACKAGE_TEST=1 bash tests/package/install-upgrade-remove.sh <v1.0.0 tree>`,
  exit 0 (1.0.0 built from tag `v1.0.0`, upgraded to 1.0.1, removed, fresh
  install, `rpm -V`, removed).
