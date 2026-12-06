# Test audit and official run: ozo-znap-and-zhip 1.0.1 (2026-12-06)

Auditor: Contesta. Branch `development` at `f06c7fc`, working tree clean.
Tests written by Linny.

**Verdict: Green and sound.** Every suite passed on both lab VMs and every
headline fix's test fails on 1.0.0 for the right reason. Two weak spots: the
ZZ-3 test can't catch ZZ-3 on its own (its companion test does), and the unit
fake ignores snapshot sort order (only the integration suite catches an
ordering regression). No package lifecycle test exists in the repo.

## The run

| Suite | Command (from `/root/work/ozo-znap-and-zhip`) | Host | Exit | Result |
|---|---|---|---|---|
| Unit | `bats tests/unit` (as root) | `ozo-lab-alma10` (AlmaLinux 10.3, bash 5.2.26, Bats 1.11.1, ShellCheck 0.10.0) | 0 | 49/49 pass, 0 skip |
| Unit | `bats tests/unit` (as root) | `ozo-lab-debian13` (Debian 13, bash 5.2.37, Bats 1.11.1, ShellCheck 0.10.0) | 0 | 49/49 pass, 0 skip |
| Unit, clean machine | `bats tests/unit` as a non-root user in a `debian:13` podman container with only bats, bats-support, bats-assert, shellcheck (no zfs, ssh, rpmbuild) | container on Alma | 0 | 49/49 pass |
| Integration | `OZO_ZZ_INTEGRATION=1 bats tests/integration` (target Alma ZFS 2.2.12, source Debian ZFS 2.3.9) | Alma | 0 | 6/6 pass, 47 s |
| Integration, reversed | `OZO_ZZ_INTEGRATION=1 OZO_ZZ_SOURCE_HOST=ozo-lab-alma10 bats tests/integration` | Debian | 0 | 6/6 pass |
| Test build | `OZO_RPMBUILD_TOPDIR=<scratch> OZO_RPMBUILD_NOSIGN=1 bash ozo-rpmbuild.sh` | Alma | 0 | `ozo-znap-and-zhip-1.0.1-1.el10.noarch.rpm`; spec lint 0 errors, 2 warnings |
| Package lifecycle | none in the repo | | | not run (see finding 3) |

Lab left as found: no `ozotest-*` pools or image files, no loop devices, no
leftover files in `/tmp` or `/var/tmp`; pulled container image removed.

## Fails on the old code? (spot checks)

Ran on Alma against `5b333b2:ozo-znap-and-zhip.sh` (1.0.0) with one testability
edit (`CONFDIR` overridable by `OZO_ZNAP_AND_ZHIP_CONFDIR`), via
`OZO_SCRIPT_UNDER_TEST`, in a scratch copy:

- "target retention prunes the received zvol to DHISTORY": **fails** on 1.0.0
  (11 snapshots kept, expected 3). Right reason.
- "source retention compares numbers, not strings": **fails** (11 kept). Right reason.
- "source snapshots are destroyed as SUSER", "a failed receive exits 1",
  "after a failed ship the next run recovers", "a manual snapshot on the
  source doesn't break the next incremental": **all fail** on 1.0.0.
- "target retention never touches a local dataset with the source's name
  (ZZ-3)": **passes** on 1.0.0 (Linny says so too; 1.0.0 never pruned the target). See finding 1.

Linny's claims hold for the headline bugs.

## Findings

1. **Hollow** `tests/unit/ozo-znap-and-zhip.bats:192-202` ("target retention
   never touches a local dataset with the source's name (ZZ-3)"). The local
   snapshots are named `@local1`..`@local6`, which the script's
   managed-snapshot filter never selects, so the test can't see the ZZ-3 bug.
   **Verified:** in a scratch copy I put the 1.0.0 shape back (prune the
   target's `${SZPOOL}/${SZVOL}`, listed directly); this test still passed.
   With the local snapshots renamed to the script's own pattern
   (`@src.example.com-20250101-00000N`) it failed, as it should. The companion
   test (line 183) does catch the regression, so the green is still
   trustworthy. Fix: name the local snapshots `@origin` and
   `@src.example.com-YYYYmmdd-HHMMSS`. Linny.
2. **Missing** (unit fake doesn't model ordering): `tests/unit/stubs/zfs:44`
   drops `-s`/`-S`, so the list order is always file order. **Verified:**
   changing both `-s createtxg` to `-S createtxg` (newest first, so pruning
   would destroy the newest snapshots) passed all 35 script unit tests; the
   integration test "several cycles" caught it. Fix: have the fake sort by
   createtxg for `-s createtxg` (reverse for `-S`), or fail on any sort key it
   doesn't implement; add a unit test seeding snapshots out of createtxg order
   in the state file. Linny.
3. **Missing:** no RPM lifecycle test (install 1.0.0, edit cron file and a
   config, upgrade to 1.0.1, check `%config(noreplace)` and modes, remove,
   fresh install, `rpm -V`). The other three repos have one; this one was done
   by hand (REVIEW-2026-12-06-CODE.md "Method"). Model:
   `ozo-rdiff-backup/tests/package/install-upgrade-remove.sh`, which builds no
   old RPM itself, or ozo-virt-install's `package-test.sh`, which does. Linny.
4. **Hollow (name claims more)** `tests/unit/ozo-znap-and-zhip.bats:227`:
   "SHISTORY or DHISTORY of 0 is refused, so the incremental base is never
   pruned" tests only `SHISTORY=0`. Add `DHISTORY=0` (and `-1`, `abc`). Linny.
5. **Missing** (validation and error paths with no test): SUSER pattern;
   SCOMPRESSION, SDEDUP, SVOLBLOCKSIZE, SSIZE patterns; SSHPORT `0` and
   `65536`; invalid DZPOOL; the config **directory** not root-owned or
   group/other-writable (only files are tested); a `*conf` entry that isn't a
   regular file; a config with a syntax error ("Unable to read"); source zvol
   creation failing; `zfs snapshot` failing on the source; the send side of
   the pipe failing (`PIPESTATUSES[0]`); snapshot listing failing (status 2,
   "Unable to list the snapshots"); local or remote `zfs` missing; the target
   parent dataset can't be created; lock file can't be opened. For each:
   inject the failure with the existing `fail`/`sshfail` globs or a config
   override, assert exit 1, the named `err` message, and (where it matters)
   that no `zfs recv`/`destroy` ran. Linny.
6. **Fragile** `tests/integration/ozo-znap-and-zhip.bats:55` and `:141`:
   `journalctl --since "-2 min"` can match a previous run's message (two runs
   within two minutes would let the second pass on the first's log). Record
   the start time per test and use `--since "@${START}"`, as
   ozo-mariadb-backup's restore tests do. Linny.
7. **Note** `tests/integration/integration_helper.bash:31`: with
   `OZO_ZZ_INTEGRATION=1` but not root, every test **skips** and the run exits
   0. Once someone has opted in, a missing precondition should fail, not skip.
   Same pattern in the other three repos. Linny.
8. **Note:** test counts in `REVIEW-2026-12-06-CODE.md` ("47 tests", "5
   tests", "Evidence") are stale; KNOWLEDGE.md (49 unit, 6 integration) is
   right. Linny.

## Documented commands

- README "Testing" and KNOWLEDGE.md commands work as written (unit,
  integration, test build). KNOWLEDGE.md's lab one-liner also works.
- Unit tests need no production environment: confirmed in a clean container
  as non-root with no ZFS or SSH installed.

## What I read

In full: `ozo-znap-and-zhip.sh`, `ozo-rpmbuild.sh`, every file under `tests/`,
README "Testing", KNOWLEDGE.md, REVIEW-2026-12-06-CODE.md. Not read: the
security and licence reviews. Not checked: signing on the real build hosts.

## Final run (Contesta, 2026-12-06)

Branch `development` at `3fa803b`, working tree clean. Re-audit of Linny's
fixes (commit `189f497`; recorded in LOG.md, not in a section here).

**Verdict: Green and sound.** Every suite passed on both lab VMs and in the
clean container, with no skips; findings 1-8 are fixed, and the ZZ-3 and
sort-order tests now fail on the bugs they name.

| Suite | Command | Host | Exit | Result |
|---|---|---|---|---|
| Unit | `bats tests/unit` (root) | `ozo-lab-alma10` | 0 | 71/71, 0 skip |
| Unit | `bats tests/unit` (root) | `ozo-lab-debian13` | 0 | 71/71, 0 skip |
| Unit, clean machine | `bats tests/unit` as non-root in `debian:13` (bats, helpers, shellcheck, bzip2 only; no zfs, ssh) | podman on Alma | 0 | 71/71, 0 skip |
| Integration | `OZO_ZZ_INTEGRATION=1 bats tests/integration` (source Debian) | Alma | 0 | 6/6, 47 s |
| Integration, reversed | `OZO_ZZ_INTEGRATION=1 OZO_ZZ_SOURCE_HOST=ozo-lab-alma10 bats tests/integration` | Debian | 0 | 6/6, 55 s |
| Integration, opted in as `nobody` | `OZO_ZZ_INTEGRATION=1 bats tests/integration` | Alma | 1 | 6 not ok, 0 skip (as intended) |
| Package | `OZO_ZZ_PACKAGE_TEST=1 bash tests/package/install-upgrade-remove.sh /var/tmp/ozotest-zz-v1.0.0` (tree from `git -c core.autocrlf=false archive v1.0.0`) | Alma | 0 | 33/33 PASS, 1.0.0 → 1.0.1, package left removed |

Mutation checks (scratch copies on Alma, via `OZO_SCRIPT_UNDER_TEST`):

- ZZ-3, 1.0.0 shape (target pruning lists and prunes `${SZPOOL}/${SZVOL}`):
  the ZZ-3 test fails at `assert_output "6"` (actual 3: the local
  snapshots were destroyed). Right reason. Finding 1 fixed.
- `-s createtxg` → `-S createtxg`: 14 unit tests fail, including the new
  "retention and the incremental base follow createtxg order". Finding 2 fixed.
- Send-side status ignored (`PIPESTATUSES[0]` check removed): only
  "a send that fails after the receive succeeded" fails. `failafter` works.
- Directory check removed: both new conf-dir tests fail. Owner check removed:
  the file-owner test and the dir-owner test fail (the split `stat`
  variables work; the file test no longer passes on the dir check).
- Local `zfs` check removed: "no local zfs" fails (`path_without` hides the
  real zfs on the VM).

Remaining (none blocks):

1. **Note** `tests/package/install-upgrade-remove.sh:134` "no pool or
   dataset was touched": `ozotest-zz-nopool` never exists, and the script
   never creates pools, so this check can't fail. The SSH-failure check
   before it is the real guard. Rename or drop. Linny.
2. **Note** `tests/package/install-upgrade-remove.sh:97`: rpmlint is
   printed, not judged (5 errors today, all deliberate modes or spelling of
   "zfs"). ozo-virt-install's package test allows exactly the expected
   errors; consider the same. Linny.
3. **Note:** this file had no "Fixes" section from Linny; the fixes are
   only in LOG.md and the commit. Fine as a record, just inconsistent with
   the other three repos.

Lab left as found: no `ozotest-*` pools, files or loop devices; package
removed, no `/etc/cron.d` leftovers; pulled `debian:13` image removed.
