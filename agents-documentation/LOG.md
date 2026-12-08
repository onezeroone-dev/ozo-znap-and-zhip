# Session log

Newest first. Use 3–6 lines per session.

## 2026-12-07 (release 2.0.1)

Agents: the consultant (merge-release).

- Squash-merged PR #3 into `main` (790ef40) and released [v2.0.1](https://github.com/onezeroone-dev/ozo-znap-and-zhip/releases/tag/v2.0.1), approved by the human. `development` rebuilt from the new `main`.
- Next: the human builds and publishes the RPMs (STATUS step 0).

## 2026-12-07 (2.0.1: doc-directory modes)

Agents: the consultant (coordination, handoff), Linny (fix, built-RPM lint, regression test), Commela (wording), Contesta (official run and audit).

- The published 2.0.0 RPM had 0775 doc and licence directories (default ACL on the build hosts' `/srv/rpmbuild`); rpmlint missed it because only the spec was linted. Fixed as ozo-rdiff-backup 2.0.1 did (D8); version 2.0.1.
- Contesta: Green and sound (unit 91/91; package test 37/37 on EL10 (needs ZFS on the host, so EL10 only)).

## 2026-12-07 (release 2.0.0)

Agents: the consultant (merge-release).

- Squash-merged PR #2 into `main` (966b4c8) and released [v2.0.0](https://github.com/onezeroone-dev/ozo-znap-and-zhip/releases/tag/v2.0.0), approved by the human. `development` rebuilt from the new `main`.
- Next: build the RPMs on both RPMBuild hosts (STATUS).

## 2026-12-07, later (the human's answers to the open questions; consultant's handoff)

Agents: the consultant (coordination, commits, package reruns), Linny (ZZ-2, test fixes), PaulBlart (ZZ-2 review), Commela (docs pass, 2.0.0 renumbering), Contesta (audit and official run).

- Done: the human's decisions D4-D7 (log tag; zvols only, own snapshots, read-only copies confirmed; ZZ-2 unprivileged source user with a README guard; 2.0.0).
- PaulBlart: ZZ-2 fit to release, Z1-Z3 fixed. Contesta: Green and sound (unit 87, integration 11/11 both ways, package 33/33); package rerun after the renumbering 33/33.
- Nothing merged or released; open questions for the human are in STATUS.md.

## 2026-12-07 (the human's cross-repo decisions)

Agents: the consultant (changes, commits), Contesta (audit and official run).

- The human decided: rename the log tags, refuse unsafe configuration files in every tool, and say "no Debian package yet". The log tag is now `ozo-znap-and-zhip` (D4); `journalctl -t` finds it; README, CHANGELOG and spec updated.
- New unit test fails on the previous code. Contesta: units 72/72 on AlmaLinux 10 and Debian 13, journal-reading integration tests rerun; **Green and sound**.

## 2026-12-06 (development cycle to 1.0.1; consultant's handoff)

Agents: the consultant (coordination, commits), Linny (lab set-up, review, tests, fixes), PaulBlart (security review), Lawra (licence review), Commela (docs pass), Contesta (test audit and final run).

- The human approved the onboarding plan and asked for review, failing tests and fixes in one cycle, working independently (D2); no live deployments exist.
- Added `.gitattributes` (`* text=auto eol=lf`): the Windows checkout had turned LF into CRLF.
- Sequence: PaulBlart review → Linny review, tests, fixes → Lawra → Commela → Linny lab-verifies README claims and unifies `ozo-rpmbuild.sh` switches → Contesta audit → Linny fixes her findings → Contesta final run: Green and sound.
- Not released; see STATUS.md for the release steps and the human's open questions.

## 2026-12-06 (fixes for Contesta's test audit)

Agents: Linny (for the consultant).

- Tests only, script unchanged. ZZ-3 test made real (managed-name local snapshots; fails on the 1.0.0 listing shape; on real 1.0.0 it fails at its new "received copy pruned" check). zfs fake sorts by createtxg (`-S` mutant: 14 tests fail). `stat` stub split file/dir owner (the old "file not owned by root" test was hitting the directory check). 22 new unit tests: history values, SSHPORT bounds, SUSER/DZPOOL/property patterns, conf dir owner/mode, non-file and syntax-error configs, missing local zfs/ssh, remote zfs, zfolder/zvol/snapshot creation failures, send-side failure, list failures, lock file.
- Integration: `journalctl --since @START`; opted in but not root now fails (exit 1, checked as `nobody`).
- New `tests/package/install-upgrade-remove.sh`: 1.0.0 from tag → 1.0.1 → remove → fresh → remove, on the Alma VM (needs `zfs`).
- Tests: unit 71/71 on Alma 10 and Debian 13; integration 6/6; package 33/33 on Alma. Not rerun in the clean container.

## 2026-12-06 (pre-audit pass, after Commela's docs rewrite)

Agents: Linny (for the consultant).

- Pre-audit pass. Integration suite run with the source's key line set to `restrict,from="172.16.1.3"`: 6/6, so the README's advice doesn't break `zfs send`/snapshot/destroy (restrict refuses a PTY and forwarding; checked). Lab key restored afterwards.
- New integration test: "no snapshot in common" fails the run, then the README's `zfs rename` repair ships a fresh `@origin` and the chain carries on; the renamed copy keeps its history.
- CHANGELOG 1.0.1: sentence that the upgrade doesn't edit sources' `authorized_keys` (Lawra's item), after the pruning warning.
- `ozo-rpmbuild.sh` switches unified across the four repos: `OZO_RPMBUILD_NOSIGN=1` skips signing (only the value `1`), `_topdir` always passed (default `/srv/rpmbuild`, same as the build hosts' `~/.rpmmacros`), `SOURCES`/`SPECS` created if missing, RPM path from `%{dist}`. znap's script didn't create `SOURCES`/`SPECS` (found by a scratch-tree build); fixed, and the unit setup no longer pre-creates them. 2 new unit tests.
- Tests: unit 49/49 on Alma 10 and Debian 13; integration 6/6 (restricted and normal key); unsigned EL10 build; install 1.0.0, upgrade to 1.0.1 (job file and edited cron kept), remove, fresh install `rpm -V` clean on the Alma VM.

## 2026-12-06 (after Lawra's licence review)

Agents: Linny (for the consultant).

- Rebuilt the RPM on `ozo-lab-alma10` (EL10, rpmlint 2.8.0, unsigned) with Lawra's current GPLv2 LICENSE: `incorrect-fsf-address` is gone.
- Spec `%changelog` 1.0.1: `Security:` lines for the zfs receive hardening and config-file checks. Spec Version unchanged.
- Tests after the licence and header changes: unit 47/47 on Alma 10 and Debian 13; RPM install, `rpm -V`, remove on the Alma VM (no scripted package test).

## 2026-12-06 (development cycle for 1.0.1)

Agents: Linny (briefed by the consultant).

- M2 review written ([REVIEW-2026-12-06-CODE.md](REVIEW-2026-12-06-CODE.md)): all preliminary findings confirmed except the snapshot-order hypothesis (rejected); two new must fixes (wrong incremental base after any failed ship; no first copy for sources that already had snapshots); ZZ-1 demonstrated in the lab.
- Fixed everything confirmed plus PaulBlart's ZZ-1, ZZ-3 to ZZ-7, C-1, C-3; spec and `ozo-rpmbuild.sh` reworked; version 1.0.1 with the D3 pruning warning in CHANGELOG and README.
- Added the test suite: 47 unit (pass on Alma 10 and Debian 13; 31 fail on 1.0.0), 5 integration with restore (pass, Alma 2.2.12 target, Debian 2.3.9 source). RPM built by `ozo-rpmbuild.sh` in the lab (signing stubbed), rpmlinted, install/upgrade/remove tested on EL10.
- Left uncommitted for the consultant. Next: Commela (M3), Lawra (LICENSE address), Contesta audit, the human's open questions.

## 2026-12-05 (OZO Linux Lab ready)

Agents: the consultant.

- Orchestrator-level side quest, no work on this repo itself: the human declared the OZO Linux Lab ready, and Linny has root on both lab VMs by key. STATUS.md's note on the lab was updated to match (it had said "forthcoming").

## 2026-12-04

- Agents: consultant, Linny
- Onboarding: Linny read the whole repo (script, spec, cron file, config example, build script, README, changelog) and the matching spec in `ozo-rpmbuild`.
- Created `agents-documentation/` and the onboarding plan `plans/ozo-znap-and-zhip-onboarding-plan-1.md`; added the agent-documentation block to the repo-root `CLAUDE.md`.
- Found, by reading only, serious retention and error-handling bugs and no test suite; recorded in KNOWLEDGE.md and the plan's preliminary findings. No code changed.
- Left at: plan awaiting the human's approval; lint/test environment not yet chosen.
