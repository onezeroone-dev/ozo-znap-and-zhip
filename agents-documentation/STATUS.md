# Status: resume here

Last handoff: 2026-12-07

Version **2.0.0** was released on 2026-12-07 ([v2.0.0](https://github.com/onezeroone-dev/ozo-znap-and-zhip/releases/tag/v2.0.0); PR #2, 966b4c8). It
was prepared as 1.0.1; the human renumbered it 2.0.0 on 2026-12-07 (D7) to
mark the size of the rework. Existing configurations keep working.

- **2026-12-06 cycle (D2, D3):** review, first test suite, every confirmed
  bug and PaulBlart's security items fixed; pruning works as documented
  (upgrade warning first in CHANGELOG.md and the README). Reviews:
  [CODE](REVIEW-2026-12-06-CODE.md), [SECURITY](REVIEW-2026-12-06-SECURITY.md),
  [LICENCE](REVIEW-2026-12-06-LICENCE.md), [TESTS](REVIEW-2026-12-06-TESTS.md).
- **2026-12-07, the human's decisions:** log tag `ozo-znap-and-zhip` (D4);
  behaviour confirmed: zvols only, own snapshots only, received copies
  read-only and never mounted (D5); ZZ-2, an unprivileged source user with
  `zfs allow`, `snapshot_limit` and a forced-command guard that lives in the
  README (D6; script unchanged, nothing new shipped). PaulBlart reviewed ZZ-2:
  **fit to release**, no way past the guard; his Z1-Z3 follow-ups are done.
  Commela did the docs pass.

**Contesta's official run (2026-12-07): Green and sound.** Unit 87/87 on
AlmaLinux 10, Debian 13 and a clean non-root `debian:13` container; ZFS
integration 11/11 in both directions (Alma target and Debian source, and
the reverse with SELinux enforcing); package test 33/33 (1.0.0 to the new
build). Guard mutation checks: 11 of 12 killed (the survivor, `eval` in
place of `"$@"`, is harmless while the character filter holds). After the
renumbering the consultant reran the package test (33/33) and Linny the
units (87/87, both VMs); the build test now reads the version from the
spec. Commands: README "Testing" and KNOWLEDGE.md.

## Blocker

None. The RPM build waits on the human (step 1).

## Next steps

0. **Packaging defect in the published 2.0.0 RPM (found 2026-12-07):**
   `/usr/share/doc/ozo-znap-and-zhip` and `/usr/share/licenses/ozo-znap-and-zhip` are packaged
   0775 (`rpm -qlvp` on the published EL10 RPM). Cause: the build host's
   deliberate default ACL on `/srv/rpmbuild`, and the spec has no
   `%defattr`. rpmlint didn't catch it because `ozo-rpmbuild.sh` lints only
   the spec, not the built RPM. Fix as ozo-rdiff-backup 2.0.1 (D9): add
   `%defattr(-,root,root,0755)` as the first line of `%files` (the team
   standard, `claude/knowledge/linux-pitfalls.md`), lint the built RPM too,
   add the default-ACL regression test, release 2.0.1. Awaiting the human's
   go-ahead. The human builds by pulling `main` and running
   `./ozo-rpmbuild.sh`.

1. **Build the RPMs:** download and extract the v2.0.0 release tarball on
   each RPMBuild host (EL9 and EL10) and run `bash ozo-rpmbuild.sh` (first real
   run of the rewritten script and its signing path: watch the first one).
   Copy the spec to `~/Git/Orchestrator/ozo-rpmbuild/SPECS/`.
2. Later, optional: a GitHub security advisory for 1.0.0's weaknesses after
   the release (Lawra's L-5; ozo-mariadb-backup's draft is a template).

## Done but unverified

- `ozo-rpmbuild.sh` on the real EL9 and EL10 build hosts, including signing
  (lab builds used `OZO_RPMBUILD_NOSIGN=1`).
- RPM upgrade on EL9 (no EL9 machine with ZFS; EL10 only).
- The unprivileged-source setup on EL9 and on ZFS older than 2.2. The
  README's reserve-dataset advice is standard ZFS, not tested here.

## Open questions

None.
