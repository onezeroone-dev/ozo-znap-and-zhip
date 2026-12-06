# Session log

Newest first. Use 3–6 lines per session.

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
