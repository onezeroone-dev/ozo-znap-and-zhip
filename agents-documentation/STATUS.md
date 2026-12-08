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

0. **2.0.1 released 2026-12-07** ([v2.0.1](https://github.com/onezeroone-dev/ozo-znap-and-zhip/releases/tag/v2.0.1), PR #3). Built and published by the human on 2026-12-07; the 2.0.0 RPMs were removed from the public server as superseded. The human builds by pulling `main` and running `./ozo-rpmbuild.sh`.
   **2.0.1 (2026-12-07, D8):** the published 2.0.0 RPM had 0775
   `/usr/share/doc/ozo-znap-and-zhip` and `/usr/share/licenses/ozo-znap-and-zhip`, caused by the build
   hosts' deliberate default ACL on `/srv/rpmbuild`. Fixed with
   `%defattr(-,root,root,0755)`; `ozo-rpmbuild.sh` now also lints the built
   RPM (filters in `ozo-znap-and-zhip.rpmlintrc`, each deliberate); the package test
   applies a default ACL as a regression test. **Contesta 2026-12-07: Green
   and sound**: unit 91/91 on ozo-lab-alma10 and ozo-lab-debian13,
   package test 37/37 on EL10 (needs ZFS on the host, so EL10 only); the tests fail on 2.0.0 and on 2.0.1 without `%defattr`;
   the built-RPM lint stops the build before signing.
0b. **Next pass (the human, 2026-12-07; not urgent):** the RPM build warns
   that `GPL-2.0-only` is not a valid licence. **Hypothesis**, not checked:
   it's EL9's rpmlint 1.x, whose licence list predates SPDX identifiers
   (EL10's rpmlint 2.x and Fedora use SPDX). Find which host warns and the
   exact message, then either filter it in `ozo-znap-and-zhip.rpmlintrc` for 1.x only or
   use the identifier each release expects; keep the licence itself
   GPL-2.0-only. Linny, with Lawra on the wording.
1. **Done 2026-12-07:** the human built the 2.0.0 RPMs on both RPMBuild VMs (pull `main`, `./ozo-rpmbuild.sh`; not from a release tarball) and published them.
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
