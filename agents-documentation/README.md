# Agent documentation: OZO Znap and Zhip

OZO Znap and Zhip is a Bash script, packaged as a noarch RPM for Enterprise
Linux 9 and 10, that runs on a ZFS backup _target_, pulls `zfs send` streams
from each _source_ host over SSH into a local pool, and keeps a set number of
snapshots at each end.

These files carry project state between sessions. They're written for an
agent, but they're readable by the operator. They're maintained by the
`handoff` skill.

## Reading order for a new session

1. [STATUS.md](STATUS.md): where things stand and what to do next. Start here.
2. [PLAN.md](PLAN.md): goals and milestones, done and pending.
3. [KNOWLEDGE.md](KNOWLEDGE.md): facts, commands, pitfalls and expertise.
4. [DECISIONS.md](DECISIONS.md): why things are the way they are.
5. [SOURCES.md](SOURCES.md): research references.
6. [LOG.md](LOG.md): session history, if you need more context.

Approved plans are kept in [plans/](plans/), named
`<project>-<subject>-plan-<variant>.md`.

## Other project docs

- [../README.md](../README.md): installation, configuration variables, cron and SSH setup.
- [../CHANGELOG.md](../CHANGELOG.md): release history (1.0.0 only).
- [../ozo-znap-and-zhip.sh](../ozo-znap-and-zhip.sh): the script itself (installed to `/usr/sbin`).
- [../ozo-znap-and-zhip.spec](../ozo-znap-and-zhip.spec): RPM spec; an identical copy lives in the `ozo-rpmbuild` repo under `SPECS/`.
- [../ozo-znap-and-zhip-host.conf.example](../ozo-znap-and-zhip-host.conf.example): per-source job template.
- [../ozo-znap-and-zhip](../ozo-znap-and-zhip): the `/etc/cron.d` file.
- [../ozo-rpmbuild.sh](../ozo-rpmbuild.sh): packs the tarball, lints, builds and signs the RPM on a build host.
- [../LICENSE](../LICENSE): GNU GPL version 2.

## Contributors

Agents who have worked on this project, with their role. Each handoff adds
anyone new. Commela builds the credits in the repo's root README from this
list, so keep it accurate and don't remove past contributors.

- Claude (consultant): onboarding setup and coordination
- Linny: Senior Server Engineer; onboarding plan, M2 code review, test suite and the 2.0.0 fixes; 2.0.1 packaging fix
- PaulBlart: security review (2026-12-06); review of the unprivileged-source setup (2026-12-07)
- Lawra: licensing review (2026-12-06)
- Commela: comments, README, SECURITY.md and credits (2026-12-06); documentation pass (2026-12-07)
- Contesta: test audit (2026-12-06); official runs (2026-12-07)
