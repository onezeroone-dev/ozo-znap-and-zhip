# Plan

## Goal

OZO Znap and Zhip is understood, reviewed and documented by the team; its
known bugs are written down with fixes proposed; and it has an automated test
suite (Bats and `shellcheck` with ZFS and SSH stubbed, plus a separate real-ZFS
send, receive and restore test in a throwaway VM) whose command is in the
README and KNOWLEDGE.md. Fixes were made in the same cycle (D2).

## Milestones

Legend: `[x]` done · `[~]` in progress · `[ ]` pending · `[-]` dropped

- [x] **M1: Understand the project** (done 2026-12-06; remaining questions for the human are in STATUS.md): read every file, record architecture,
  behaviour and open questions. First pass done 2026-12-04 (KNOWLEDGE.md); open
  questions in STATUS.md await the human. Plan:
  [plans/ozo-znap-and-zhip-onboarding-plan-1.md](plans/ozo-znap-and-zhip-onboarding-plan-1.md), section 1.
- [x] **M2: Initial code review** (done 2026-12-06: [REVIEW-2026-12-06-CODE.md](REVIEW-2026-12-06-CODE.md) by Linny, [REVIEW-2026-12-06-SECURITY.md](REVIEW-2026-12-06-SECURITY.md) by PaulBlart): Linny reviews script, spec, cron and build
  script (shellcheck, rpmlint, error handling, restore path, scheduling,
  logging), grouped must fix / should fix / consider; PaulBlart reviews the
  SSH trust model. Plan section 2.
- [x] **M3: Comments and documentation pass with Commela** (done 2026-12-06: README, SECURITY.md, house-style comments, Acknowledgements; Lawra's licence review [REVIEW-2026-12-06-LICENCE.md](REVIEW-2026-12-06-LICENCE.md)): comments and README
  reviewed in the house style, restore procedure documented, README credits
  added. Plan section 3.
- [x] **M4: Automated test suite** (done 2026-12-06: Contesta's final run, Green and sound, [REVIEW-2026-12-06-TESTS.md](REVIEW-2026-12-06-TESTS.md)) (2026-12-06: 47 Bats unit tests incl. shellcheck and the build script, 5 real-ZFS integration tests with restore, RPM install/upgrade/remove done by hand on EL10; left: Contesta audit, EL9 package test, automating the package test): missing today, so CRITICAL. Bats unit tests
  with stubs, `shellcheck`, RPM install/upgrade/remove test, and a real-ZFS
  integration test in a throwaway VM. Plan section 4.
- [x] **M5: First development cycle (on `development`)** (2026-12-06: all confirmed must and should fixes plus PaulBlart's this-cycle items done as 1.0.1 (renumbered 2.0.0 on 2026-12-07, D7), uncommitted for the consultant; left: Commela docs pass (M3), Contesta audit, release): fix
  snapshot pruning, which never works today: the target lists `SZPOOL/SZVOL`
  locally, counts snapshots on the parent dataset, and compares counts as
  strings, so backup targets keep every snapshot and are probably filling up.
  Check free space on live targets as part of this. Asked for by the human
  2026-12-04. Details: KNOWLEDGE.md and plan section 2.
- [x] **M6: The human's 2026-12-07 decisions** (done 2026-12-07: log tag D4, behaviour confirmed D5, ZZ-2 unprivileged source D6 with PaulBlart's review, renumbered 2.0.0 D7; Contesta Green and sound)
- [x] **M7: Release 2.0.0** (done 2026-12-07: [v2.0.0](https://github.com/onezeroone-dev/ozo-znap-and-zhip/releases/tag/v2.0.0); RPMs built and published by the human)
- [x] **M8: Release 2.0.1** (done 2026-12-07: [v2.0.1](https://github.com/onezeroone-dev/ozo-znap-and-zhip/releases/tag/v2.0.1); doc-directory modes, D8; Contesta Green 2026-12-07; `merge-release`, then the human builds and publishes)

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-znap-and-zhip-onboarding-plan-1.md` | Approved | Written by Linny 2026-12-04; approved by the human 2026-12-06. |
