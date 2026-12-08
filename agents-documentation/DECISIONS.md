# Decisions

Append-only. Newest at the bottom. To change a decision, add a new entry that
supersedes the old one, and note that in the old entry.

## D1: Work on branch development for onboarding (2026-12-04)

- **Decision:** Onboarding work (agent documentation, plan, later review and
  test work) happens on the `development` branch, not on `main`.
- **Alternatives:** Working on `main`; a per-task feature branch.
- **Why:** Decided by the human on 2026-12-04. It keeps `main` matching what
  has been packaged and released while the team gets to know the project; the
  human squash-merges into `main` when ready.
- **Revisit if:** The human sets a different branching convention for this repo.

## D2: Review, failing tests and fixes in one cycle (2026-12-06)

- **Decision:** The human approved onboarding plan variant 1 (`plans/ozo-znap-and-zhip-onboarding-plan-1.md`). The team reviews, writes tests that fail on today's
  bugs, and fixes them in the same development cycle, working independently
  without waiting for the human to read the review first. Version bumps:
  +0.0.1 for fixes only, +0.1.0 if backwards-compatible features are added.
  All work goes to the published `development` branch, so any change can be
  rolled back from git history (the cycle started at `175569f`).
- **Alternatives:** Review only, with fixes after the human reads the findings
  (the plan's original wording).
- **Why:** Decided by the human on 2026-12-06. No live deployments exist (the
  human, 2026-12-06), so fixes carry no risk to running systems and no
  interim stopgaps are needed.
- **Revisit if:** A fix changes what operators see in a way the human hasn't
  approved; raise it rather than shipping it.
- **Note (2026-12-07):** For this cycle's release, the version-bump rule is
  overridden by D7: the release is 2.0.0, not 1.0.1.

## D3: Pruning is fixed as documented, with an upgrade warning (2026-12-06)

- **Decision:** Pruning, which has never worked, is fixed so that it honours
  the documented retention settings by default. The first run after upgrading
  deletes the backlog beyond the retention setting, so CHANGELOG.md and the
  README carry a prominent upgrade warning telling operators to check their
  retention settings first. This counts as a fix (patch bump).
- **Alternatives:** Make pruning opt-in behind a new setting (a minor bump),
  so upgrades delete nothing.
- **Why:** Decided by the human on 2026-12-06: the documented behaviour is the
  intent, and there are no live deployments.
- **Revisit if:** A live deployment turns up before the release.

## D4: Log tag `ozo-znap-and-zhip` instead of `OZO Znap and Zhip` (2026-12-07)

- **Decision:** The syslog tag is the package name, `ozo-znap-and-zhip`. Message texts
  are unchanged.
- **Alternatives:** Keep the old tag and document `journalctl -g` (the
  2026-12-06 state).
- **Why:** Decided by the human on 2026-12-07, for all four OZO Systems
  Automation tools. The old tag contains a space, so journald never set
  `SYSLOG_IDENTIFIER` and `journalctl -t` could never find the messages.
  No live deployments exist, so no operator filters break; the CHANGELOG
  and README still tell operators to update searches for the old tag.
  Folded into the unreleased version on `development`.
- **Revisit if:** Never expected; a further rename would break filters.

## D5: Zvols only, own snapshots only, received copies read-only (2026-12-07)

- **Decision:** Confirmed by the human on 2026-12-07, answering the open
  questions from the 2026-12-06 review: (1) the script backs up **zvols
  only**, not ZFS filesystems; (2) pruning removes **only the script's own
  snapshots** (`@origin` and `@<SHOSTFQDN>-YYYYmmdd-HHMMSS`), as implemented;
  (3) received copies are **read-only and never mounted automatically**
  (`recv -u`, `readonly=on`), as implemented; (4) the version stays
  **1.0.1**, because the new environment overrides
  (`OZO_ZNAP_AND_ZHIP_CONFDIR`, `OZO_ZNAP_AND_ZHIP_LOCKFILE`,
  `OZO_RPMBUILD_TOPDIR`, `OZO_RPMBUILD_NOSIGN`) are test seams, not operator
  settings.
- **Alternatives:** Support filesystems; prune every snapshot; leave received
  datasets writable or mountable; bump to 1.1.0.
- **Why:** The human's confirmation of the behaviour 1.0.1 already has. ZZ-1
  showed that mounting received data lets a source attack the target.
- **Revisit if:** Filesystem support is wanted (then Consider 6 in the code
  review, refusing a received dataset that isn't a `volume`, becomes moot and
  the receive hardening needs filesystem tests again).
- **Note (2026-12-07):** Point (4) is superseded by D7: the release is
  numbered 2.0.0. Points (1) to (3) stand.

## D6: ZZ-2: unprivileged source user with delegation and a documented guard (2026-12-07)

- **Decision:** The human said yes to ZZ-2 on 2026-12-07. The target may log
  in to a source as an unprivileged user: `zfs allow -u <user>
  snapshot,send,destroy,mount <pool>/<zvol>`, plus an `authorized_keys` line
  `restrict,from="<target>",command="/usr/local/sbin/ozo-znap-and-zhip-guard
  <pool>/<zvol> ..."`. The guard is a short POSIX `sh` script **given in the
  README** for the operator to install on each source; it isn't packaged. It
  allows only the exact commands the script sends (`true`, `command -v zfs`,
  three `zfs list` forms, `zfs snapshot`, `zfs send -p [-i]`, `zfs destroy` of
  one snapshot) for the named zvols, runs them as words without a shell, and
  refuses everything else, logging a printable, single-line copy cut to 200
  characters (PaulBlart Z2). The zvol must be created by the operator
  (the guard refuses `zfs create`). The user's password is `*` (key login
  works without PAM) and its home, `.ssh` and `authorized_keys` belong to
  root (0755/0755/0644), so it can't change its key line (PaulBlart Z3).
  Residual risk, documented in the README (PaulBlart Z1): a compromised
  target can read the zvol, destroy *any* of its snapshots (an
  administrator's too), make snapshots without limit until the pool fills
  (mitigated by `snapshot_limit` = SHISTORY + 1 + the administrator's own,
  which binds the delegated user and not root, and by reservations), and load
  the source with sends. PaulBlart reviewed the design on 2026-12-07: fit to
  release, no way past the guard found. Root setups keep working unchanged
  (`SUSER=root`); the script didn't change. Recommended in the README; root
  stays documented as the simple option. Version stays **1.0.1** (nothing new
  is shipped; README, CHANGELOG and tests only).
- **Alternatives:** (a) Ship the guard in the RPM (for example
  `/usr/libexec/ozo-znap-and-zhip/guard` or a `-source` subpackage): testable
  and upgradable, but the RPM goes on the *target*, sources may be Debian or
  anything with ZFS, so operators would copy it by hand anyway; and it would
  make this 1.1.0. (b) The whole guard inline in `command="..."`: nothing to
  install, but a 600-character line that operators can't review. (c)
  Delegation only, no forced command: delegated `destroy` also destroys the
  zvol itself (Verified, ZFS 2.2.12 and 2.3.9), and the key would give a shell.
  (d) Granting `create` so the script can still create the zvol: lets the
  user create datasets anywhere in the pool; rejected.
- **Why:** Least privilege with no new shipped program, as the human
  preferred. The tests extract the guard from the README, so the documented
  text is what's tested (`tests/unit/source-guard.bats`,
  `tests/integration/delegated-source.bats`).
- **Revisit if:** A Debian package or a source-side package appears (ship the
  guard then, and keep the README's copy in step), or the script's remote
  commands change (the guard must change with them; the unit test that runs
  whole cycles through the guard fails if they drift).
- **Note (2026-12-07):** "Version stays 1.0.1" is superseded by D7: the
  release is 2.0.0. The rest of D6 stands.

## D7: Release as 2.0.0 (2026-12-07)

- **Decision:** The next release is **2.0.0**, replacing the unreleased
  1.0.1 everywhere (README, CHANGELOG, SECURITY.md, spec, `ozo-rpmbuild.sh`,
  script header). 1.0.1 never shipped, so it gets no entry of its own; 1.0.0
  stays as released history. Decided by the human on 2026-12-07, for all four
  OZO Systems Automation tools. This is a deliberate major-version signal,
  which the global versioning rule allows, not a breaking change: existing
  configurations still work.
- **Alternatives:** 1.0.1, as the patch rule gives for fixes only (D2, D5).
- **Why:** In the human's words, to err on the side of caution about possible
  live deployments given the volume of changes, and because it's "fitting,
  since they can also be considered the first 'Andy + Claude' versions". The
  CHANGELOG entry and the README's upgrade note each say in one sentence that
  2.0.0 marks a large reworking and that existing configurations keep
  working, so operators aren't alarmed.
- **Revisit if:** Never expected for this release; later releases go back to
  the patch and minor rules.

## D8: %defattr 0755 and lint the built RPM; release as 2.0.1 (2026-12-07)

- **Decision (the human, 2026-12-07):** add `%defattr(-,root,root,0755)` as
  the first line of `%files` (the team standard in
  `claude/knowledge/linux-pitfalls.md`), lint the built RPM as well as the
  spec in `ozo-rpmbuild.sh`, and release as 2.0.1.
- **Alternatives:** remove the build hosts' default ACL (rejected: the
  human keeps it so the `rpmbuild` group shares the tree); leave it as a
  later hardening (rejected once the published RPM was shown to have 0775
  directories).
- **Why:** a package's modes shouldn't depend on the host that built it,
  and linting only the spec can't see directory modes.
- **Revisit if:** the package ever needs a group-writable directory (give
  it an explicit `%attr`).

