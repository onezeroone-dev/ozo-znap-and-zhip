# Status: resume here

**Update 2026-12-06 (Linny, fixes for Contesta's test audit, [REVIEW-2026-12-06-TESTS.md](REVIEW-2026-12-06-TESTS.md)):** uncommitted test changes on `development` for the consultant to commit; no script change. All eight findings addressed: ZZ-3 test now uses managed-name local snapshots; the zfs fake honours `-s`/`-S createtxg`; history test covers DHISTORY, `-1`, `abc`; new `tests/package/install-upgrade-remove.sh`; integration uses the run's start time and fails (not skips) when opted in but not root; 22 new unit tests for validation and error paths. Now 71 unit tests (57 script, 11 build, 3 shellcheck), 6 integration, 33 package checks, all passing in the lab. Next: Contesta reruns her official run on the new suite. Counts in the older text below are historical.

**Update 2026-12-06 (Linny, pre-audit pass, after Commela's docs commit):** uncommitted changes on `development` for the consultant to commit; see the top LOG.md entry. `ozo-rpmbuild.sh` test switches are now the same in all four OZO Systems Automation repos (`OZO_RPMBUILD_TOPDIR`, `OZO_RPMBUILD_NOSIGN=1`; see KNOWLEDGE.md). Next: Contesta's official audit and run.

Last updated: 2026-12-06 (Linny, development cycle for 1.0.1)

Version **1.0.1** is written and tested on `development`, **not yet
committed** (the consultant commits). The M2 code review is done
([REVIEW-2026-12-06-CODE.md](REVIEW-2026-12-06-CODE.md)); every confirmed must
fix and should fix, and PaulBlart's this-cycle items (ZZ-1, ZZ-3 to ZZ-7, C-1,
C-3) are fixed. Pruning now works as documented, with the D3 upgrade warning
at the top of the CHANGELOG entry and in the README. The project has a test
suite: 47 Bats unit tests (stubs only) pass on AlmaLinux 10 and Debian 13; 5
real-ZFS integration tests (several cycles, retention, restore with checksum
comparison, ZZ-1 hostile stream, upgrade from a 1.0.0 chain, recovery) pass
between the lab VMs. 31 of the unit tests fail on the 1.0.0 code, as they
should.

Version reasoning: 1.0.1, a patch. Everything is a fix or hardening of
documented behaviour; the environment overrides `OZO_ZNAP_AND_ZHIP_CONFDIR`,
`OZO_ZNAP_AND_ZHIP_LOCKFILE` and `OZO_RPMBUILD_TOPDIR` are test seams, not
operator settings. If the human counts them as settings, it's 1.1.0.

## Next steps

1. Consultant: review the diff, commit and push `development`.
2. Commela: M3 docs pass (README SSH section, Restore and Monitoring sections,
   retention in time, comments, `## Acknowledgements`, `SECURITY.md`); see
   "For Commela" in the cycle report and the review's deferred items.
3. Done 2026-12-06: Lawra replaced `LICENSE` with the FSF's current GPLv2
   text (EL10 rebuild: no `incorrect-fsf-address`) and reviewed the
   security-fix wording; the spec `%changelog` now has `Security:` lines.
4. Contesta: audit and run the suite (the code is now mature): `bats
   tests/unit` and `OZO_ZZ_INTEGRATION=1 bats tests/integration` on the lab.
5. The human: answer the review's open questions (zvols only or filesystems
   too; prune only this script's snapshots; read-only received datasets; the
   syslog tag), decide on ZZ-2 (delegated user and forced command), turn on
   private vulnerability reporting.
6. Release: copy the spec to `~/Git/Orchestrator/ozo-rpmbuild/SPECS/`, build on
   both RPM build hosts with `ozo-rpmbuild.sh` (first run of the new script on
   the real hosts: watch it), then `merge-release`.

## Done but unverified

- `ozo-rpmbuild.sh` on the real EL9 and EL10 build hosts (lab build on EL10
  with signing stubbed, and unit tests with stubs, only).
- RPM install, upgrade and remove on EL9 (done on EL10 only).
- Unit tests as a non-root user (run as root in the lab; the stubs fake root
  and file owners, so they should pass as anyone).

## Open questions

- Zvols only, or ZFS filesystems too?
- Prune only this script's own snapshots (as implemented)?
- Received datasets read-only and never auto-mounted by default: acceptable?
- Change the syslog tag (spaces break `journalctl -t`; `journalctl -g` works, verified 2026-12-06)?
- **OZO Linux Lab:** `ozo-lab-alma10` (target, ZFS 2.2.12) and
  `ozo-lab-debian13` (source, ZFS 2.3.9). Details:
  `~/Git/Orchestrator/claude/labs/ozo-linux-lab.md`.
