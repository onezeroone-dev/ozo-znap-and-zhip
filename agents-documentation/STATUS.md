# Status: resume here

Last handoff: 2026-12-06

Version **1.0.1** is finished on `development`, not merged or released. The
2026-12-06 cycle (decisions D2 and D3) did the M2 review, fixed every
confirmed bug and PaulBlart's this-cycle security items, added the first test
suite, and had Lawra (licence), Commela (docs, `SECURITY.md`) and Contesta
(tests) review it. Pruning now works as documented, with the D3 upgrade
warning first in CHANGELOG.md and the README. Reviews:
[CODE](REVIEW-2026-12-06-CODE.md), [SECURITY](REVIEW-2026-12-06-SECURITY.md),
[LICENCE](REVIEW-2026-12-06-LICENCE.md), [TESTS](REVIEW-2026-12-06-TESTS.md).

**Contesta's final run (2026-12-06): Green and sound.** Unit 71/71 on
AlmaLinux 10, Debian 13 and a clean non-root `debian:13` container; ZFS
integration 6/6 in both directions between the lab VMs (including a restore
with checksum comparison); package test 33/33 (1.0.0 → 1.0.1 upgrade) on
AlmaLinux 10. Commands: README "Testing" and KNOWLEDGE.md.

## Blocker

None. Release waits on the human (step 3).

## Next steps

1. **Linny, small test follow-ups from Contesta's final run** (none blocks a
   release): `tests/package/install-upgrade-remove.sh:134` "no pool or
   dataset was touched" can't fail (the pool never exists): rename or drop;
   `:97` prints rpmlint without judging it: allow exactly the expected
   errors, as ozo-virt-install's package test does. Rerun
   `bats tests/unit` on the lab after.
2. **The human:** answer the open questions below and decide on ZZ-2 (a
   delegated non-root source user with `zfs allow` and a forced command;
   proposal in the security and code reviews).
3. **Release:** run `merge-release` (1.0.1). Then copy the spec to
   `~/Git/Orchestrator/ozo-rpmbuild/SPECS/` and build on both RPMBuild hosts
   as usual with `bash ozo-rpmbuild.sh` (first run of the rewritten script
   on the real hosts and its signing path: watch it). Copy CHANGELOG's
   security paragraph into the GitHub release notes (Lawra).

## Done but unverified

- `ozo-rpmbuild.sh` on the real EL9 and EL10 build hosts, including signing
  (lab builds used `OZO_RPMBUILD_NOSIGN=1`).
- RPM upgrade on EL9 (no EL9 machine with ZFS; EL10 only).

## Open questions

- Zvols only, or ZFS filesystems too?
- Prune only this script's own snapshots (`@origin`, `@<host>-YYYYmmdd-HHMMSS`), as implemented?
- Received datasets read-only and never auto-mounted by default: acceptable?
- A config file not owned by root, or writable by group or others, is now
  **refused** (ozo-virt-install only warns). Keep refusing? It runs as root
  from cron, which is why it's stricter.
- Change the syslog tag? Its space means `journalctl -t` never matched;
  the README documents `journalctl -g` instead (verified on EL10 and Debian 13).
- 1.0.1 or 1.1.0? The new environment overrides are treated as test seams;
  if they count as operator settings, it's a minor bump.
