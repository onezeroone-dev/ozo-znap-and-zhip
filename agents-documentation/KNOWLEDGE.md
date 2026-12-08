# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

Line numbers refer to `ozo-znap-and-zhip.sh` version 1.0.0 as read on 2026-12-04.
All of the "Pitfalls and fixes" below were confirmed and fixed in 2.0.0 (then numbered 1.0.1) on
2026-12-06; see [REVIEW-2026-12-06-CODE.md](REVIEW-2026-12-06-CODE.md).

## Environment and commands

- Shared Linux pitfalls (journald tags with spaces, libvirt after install, SSH `restrict` and host keys): `~/Git/Orchestrator/claude/knowledge/linux-pitfalls.md`.

- **Tests (2026-12-06).** Unit tests, no ZFS or network, any user:
  `bats tests/unit` (needs `bats`, `bats-support`, `bats-assert`,
  `shellcheck`; includes shellcheck as a test and the `ozo-rpmbuild.sh` tests;
  91 tests since 2.0.1, which added 4 `ozo-rpmbuild.bats` tests for the
  built-RPM lint; **Verified** 91/91 on ozo-lab-alma10, 2026-12-07).
  Integration tests, real ZFS, run only when asked, as root on a disposable
  target that can SSH as root to a disposable source:
  `OZO_ZZ_INTEGRATION=1 OZO_ZZ_SOURCE_HOST=<source> bats tests/integration`.
  In the lab: sync with `claude/labs/ozo-lab-sync.sh`, then
  `ssh ozo-lab-alma10 'cd /root/work/ozo-znap-and-zhip && bats tests/unit && OZO_ZZ_INTEGRATION=1 bats tests/integration'`
  (source defaults to `ozo-lab-debian13`; pools `ozotest-zz-isrc`/`-itgt`,
  created and destroyed per test). WSL Debian has no bats or shellcheck.
  With `OZO_ZZ_INTEGRATION=1` set, a missing precondition (not root, a pool
  name taken) **fails** the tests; only without it do they skip.
  Package test (RPM lifecycle; needs root, EL, the `zfs` package and
  `setfacl` from `acl`, so it runs on the Alma VM itself, not in a container;
  it refuses to start if the package or any of its files is already there).
  Since 2.0.1 it builds the new RPM in a tree with a group-writable default
  ACL (`setfacl -d -m u::rwx,g::rwx,o::rx`), like the build hosts'
  `/srv/rpmbuild`, and checks the doc and licence directories are
  755:root:root after the upgrade and the fresh install: the regression test
  for 2.0.0's 0775 directories (see `claude/knowledge/linux-pitfalls.md`).
  **Verified** by Linny on ozo-lab-alma10, 2026-12-07: 37/37 on 2.0.1; the
  2.0.0 tree (HEAD spec and build script, new test) fails 5 checks (rpmlint
  plus the 4 mode checks, rc=1); this tree with the 2.0.0 spec stops at
  `ozo-rpmbuild.sh`'s rpmlint (`non-standard-dir-perm ... 775`, rc=1).
  EL10 only (the VM); an EL9 container build with the ACL also gave 0755
  directories and passed rpmlint 1.11. Commands:
  `git -c core.autocrlf=false archive --prefix=ozotest-zz-v1.0.0/ v1.0.0 | ssh ozo-lab-alma10 'tar -C /var/tmp -xf -'`,
  then on the VM `cd /root/work/ozo-znap-and-zhip && OZO_ZZ_PACKAGE_TEST=1 bash tests/package/install-upgrade-remove.sh /var/tmp/ozotest-zz-v1.0.0`.
  Without `core.autocrlf=false`, `git archive` on this workstation writes
  CRLF files (the blobs are LF); the test refuses a CRLF tree.
  **Verified** 2026-12-06 (after Contesta's audit): 71/71 unit (Alma and
  Debian), 6/6 integration, package test 33/33 on Alma (EL10). Earlier:
  49/49 unit and 6/6 integration with the source's key line set to
  `restrict,from="172.16.1.3"`, as the README advises.
  **Verified** 2026-12-07 (Linny, ZZ-2): 85/85 unit on Alma, Debian and as a
  non-root user on Debian; integration 10/10 (Alma target, Debian source),
  plus the 4 `delegated-source.bats` tests in reverse (Debian target, Alma
  source with SELinux enforcing): `OZO_ZZ_INTEGRATION=1
  OZO_ZZ_SOURCE_HOST=ozo-lab-alma10 bats tests/integration/delegated-source.bats`
  run on `ozo-lab-debian13`; package test 33/33 (rpmlint now judged).
  After PaulBlart's Z1-Z3 (same day): unit 87/87 on Alma and Debian (the 2
  new refusal-logging tests fail on the earlier guard: Verified), and
  `delegated-source.bats` 5/5 in both directions. The full integration suite
  wasn't rerun after Z1-Z3 (only the helper-free delegated file changed).
  `delegated-source.bats` creates the user `ozotest-zzsrc` and
  `/usr/local/sbin/ozotest-zz-guard` on the source and removes both; it
  needs root's public key on the target (`OZO_ZZ_TARGET_PUBKEY`, default
  `/root/.ssh/id_ed25519.pub`; both lab VMs have one).
- **Package test rpmlint (2026-12-07):** the check allows exactly these
  errors on EL10 (rpmlint 2.8.0): `non-standard-executable-perm` and
  `non-readable` for the script at 700, `non-standard-dir-perm` for conf.d
  at 750 (all deliberate), and `spelling-error` for "zfs" in the Summary and
  `%description` (reported only when a hunspell dictionary is installed).
  Any other `E:` fails the test. Warning `no-manual-page-for-binary` is printed
  only. Since 2.0.1 `ozo-rpmbuild.sh` also lints the built RPM, with the same
  deliberate errors filtered in `ozo-znap-and-zhip.rpmlintrc` (plus rpmlint
  1.x's `missing-dependency-to-cron` on EL9), so an unexpected error stops the
  build before signing. The test's own check stays independent of that file.
  The old "no pool or dataset was touched" check was dropped: the pool never
  existed, so it couldn't fail (Contesta).
- **Source guard (ZZ-2, D6).** The guard lives only in README.md, in the
  code block after `<!-- ozo-znap-and-zhip-guard: ... -->`;
  `tests/extract-guard.sh` prints it (strips the list indentation), and both
  `tests/unit/source-guard.bats` and `tests/integration/delegated-source.bats`
  use that, so edit the guard in the README only. The unit copy replaces its
  one `PATH=/usr/sbin:/usr/bin:/sbin:/bin` line with the stubs (the test
  checks the line occurs exactly once). The ssh stub runs
  `SSH_FAKE_FORCED_COMMAND` with `SSH_ORIGINAL_COMMAND` set, like sshd; the
  unit test "runs whole cycles ... through the guard" fails if the script
  ever sends a command the guard doesn't know. **If you change any remote
  command in the script, change the guard in the README too.**
- Test helpers: `tests/unit/test_helper.bash` and
  `tests/integration/integration_helper.bash` define `setup()` as
  `unit_setup` / `integration_setup` (and `teardown()` as
  `integration_teardown`), so a `.bats` file can add its own set-up around them.
- `/etc/cron.d/ozo-znap-and-zhip.rpmsave` (dated 2026-12-06 18:28 UTC, "#
  operator edit") was already on `ozo-lab-alma10` before the package test
  was scripted, left by an earlier hand test. The package test moves nothing
  aside itself; it was moved aside for the run and put back. Remove it
  before the next package run (`rm /etc/cron.d/ozo-znap-and-zhip.rpmsave`).
- **Test seams** (environment, defaults unchanged): `OZO_ZNAP_AND_ZHIP_CONFDIR`
  (default `/etc/ozo-znap-and-zhip.conf.d`), `OZO_ZNAP_AND_ZHIP_LOCKFILE`
  (default `/run/ozo-znap-and-zhip.lock`), `OZO_RPMBUILD_TOPDIR` (default
  `/srv/rpmbuild`); `OZO_SCRIPT_UNDER_TEST` / `OZO_RPMBUILD_UNDER_TEST` point
  the unit tests at another copy (used to prove they fail on 1.0.0). The
  script runs `ozo-main` only when executed, so tests can `source` it.
- **Unit test design:** `tests/unit/stubs/zfs` is a small stateful fake (state
  files per simulated host, GUIDs and createtxg, one-line "streams", recv
  checks the incremental base like real ZFS); `stubs/ssh` runs the remote
  command through `bash -c` against the source state, like real ssh joins
  arguments for a remote shell (so injection tests are real). Failure
  injection: glob patterns in `$TGT/fail`, `$SRC/fail` (fail before doing
  anything), `$SRC/failafter` (do the work, then exit 1: a `zfs send` that
  writes its stream and fails) and `$SRC/sshfail`; helpers `fail_target_zfs`,
  `fail_source_zfs`, `fail_source_zfs_after`, `fail_ssh`. The fake's
  `zfs list` sorts by createtxg for `-s createtxg` (and 1.0.0's `-s creation`),
  newest first for `-S`, and refuses any other key, so a sort-order
  regression fails unit tests (since 2026-12-06; before, it ignored `-s`/`-S`
  and only the integration suite caught it). New snapshots get GUID/createtxg
  above 1000000, so keep seeded values below that. `recv` checks the base
  against the newest snapshot by createtxg. The `stat` stub fakes the owner
  separately for directories (`FAKE_DIR_OWNER`) and files
  (`FAKE_FILE_OWNER`); before 2026-12-06 one variable covered both, so the
  "file not owned by root" test was really refused at the directory check.
  `path_without CMD` gives a PATH without CMD (the lab VMs have real `zfs`
  and `ssh`). Never write `! grep` in a bats test (it can't fail); use
  `refute_grep`.
- **Test builds of the RPM** (the `ozo-rpmbuild.sh` switches are the same in
  ozo-znap-and-zhip, ozo-rdiff-backup, ozo-mariadb-backup and
  ozo-virt-install since 2026-12-06):
  `OZO_RPMBUILD_TOPDIR=<scratch dir> OZO_RPMBUILD_NOSIGN=1 bash ozo-rpmbuild.sh`
  builds unsigned in a scratch tree. The script always passes
  `--define "_topdir <tree>"` (default `/srv/rpmbuild`, which is also what the
  build hosts' `~/.rpmmacros` sets, from `ozo-rpmbuild/.rpmmacros`), creates
  `SOURCES` and `SPECS` if missing, finds its files next to itself, and names
  the RPM it signs with `rpm -E %{?dist}`. Only the exact value `1` skips
  signing. With neither variable set (the build hosts) it lints, builds the
  SRPM and RPM, and signs, as before. **Verified** 2026-12-06: stub unit tests
  (`tests/unit/*rpmbuild.bats`) on both lab VMs, and unsigned builds of all
  four on `ozo-lab-alma10` (EL10). Signing on the real build hosts: not run.
- Target platform: AlmaLinux, RHEL and Rocky Linux 9 and 10, installed from the
  One Zero One repository (`dnf -y install ozo-znap-and-zhip`). Debian packaging
  is "PENDING". **Verified**: README.
- Build: `bash ozo-rpmbuild.sh` on an EL build host with an `/srv/rpmbuild`
  tree, `rpmlint`, `rpmbuild` and a signing key, from the repo root or an
  extracted release tarball. Since 2.0.0 it reads the EL release and dist tag
  from `rpm -E` (1.0.0 hard-coded `OSRELE=10`) and stops at the first failure.
  Since 2.0.1 it lints the built RPM too (`rpmlint --file
  ozo-znap-and-zhip.rpmlintrc`, plus `--ignore-unused-rpmlintrc` when rpmlint
  2.x offers it), and the spec has `%defattr(-,root,root,0755)`.
  **Verified** by the unit tests and lab builds; not run on the real hosts.
- The spec is duplicated, identically, in `~/Git/Orchestrator/ozo-rpmbuild/SPECS/`.
  Keep both in step. **Verified**: `diff` on 2026-12-04.
- Workstation tooling: `shellcheck`, `bats`, `rpmlint`, `rpmbuild` and Docker
  are not on the Git Bash PATH, and WSL Debian 13 (trixie) has none of them
  either. **Verified**: `command -v` checks on 2026-12-04.

## Architecture and key facts

- Pull model: runs on the backup _target_ as root from `/etc/cron.d/ozo-znap-and-zhip`
  daily at 05:00, and drives each _source_ over SSH. Sources hold no
  credentials for the target. **Verified**: cron file, script.
- Each `*conf` file in `/etc/ozo-znap-and-zhip.conf.d` is one job and is
  `source`d as Bash by root, so those files are code and must be root-owned and
  not writable by others. **Verified**: lines 315–318.
- Works on zvols: if `SZPOOL/SZVOL` is missing on the source, it creates a
  sparse zvol there (`zfs create -s -V`) with the configured compression,
  dedup, block size and size. **Verified**: lines 103–117. Send/receive would
  also work for a filesystem dataset that already exists. **Inferred**.
- First run: snapshot `SZPOOL/SZVOL@origin`, full send with `-p`. Every run:
  new snapshot `SZPOOL/SZVOL@<SHOSTFQDN>-YYYYmmdd-HHMMSS` (time in
  `Europe/London`), incremental `zfs send -p -i <last> <new>` piped to
  `zfs recv -ev DZPOOL/SHOSTFQDN`. **Verified**: lines 196–251.
- With `recv -e`, the received dataset is `DZPOOL/<SHOSTFQDN>/<SZVOL>` (last
  element of the sent name appended). **Inferred** from zfs-receive(8); confirm.
- Logging: `logger -p local0.<level> -t ozo-znap-and-zhip` (D4, 2026-12-07;
  1.0.0 used `OZO Znap and Zhip`), so messages land in the journal and
  `/var/log/messages`; `journalctl -t ozo-znap-and-zhip` finds them.
- RPM: `Requires: bash` only; installs the script 0700 to `/usr/sbin`, cron
  file as `%config(noreplace)`, example config 0644; doesn't own
  `/etc/ozo-znap-and-zhip.conf.d`. `License: GPL` while LICENSE is GPL v2.
  **Verified**: spec.

## Pitfalls and fixes

Found by reading; none reproduced yet. Each is confirmed or rejected in M2.

- Target pruning lists `${SZPOOL}/${SZVOL}` on the target instead of the
  received dataset (line 295), and counts snapshots of `DZPOOL/DZFOLDER`
  (line 185), the parent, not the received zvol. Target snapshots are probably
  never pruned, so the target pool fills. **Verified** (code); effect **Inferred**.
- Retention compares counts as strings (`[[ "$A" > "$B" ]]`, lines 265 and
  292), so for example 10 snapshots is not "greater than" 3. Use `(( A > B ))`.
  **Verified**.
- Source pruning runs `zfs destroy` as `${USER}`, not `${SUSER}` (line 271).
  **Verified**.
- `ozo-program-loop` has no `return ${RETURN}`, and its output goes to
  `> /dev/null 2&>1` (line 375), which passes `2` as an argument and sends all
  output to a file named `1` in cron's working directory. Failures never reach
  the exit code, and command errors are not in the journal. **Verified** (code);
  the file-named-`1` effect is **Inferred**.
- Several messages are assigned but never logged (missing `ozo-log`: lines 162,
  212, 217, 275, 302, 373, 383); line 379 sets `MESSAGES` instead of `MESSAGE`;
  line 165 uses level `error`. **Verified**.
- Job variables are not unset between config files, so a value from one job
  (for example `SSHPORT`) leaks into the next; `SSHPORT` isn't validated.
  **Verified**.
- `source "${CONF_DIR}/${CONFIGURATION}"` uses an undefined `CONF_DIR`; it works
  only because `CONFIGURATION` is already a full path. **Verified**.
- Validation creates `DZPOOL/DZFOLDER` before checking that local `zfs` exists.
  **Verified**: lines 50–86.
- `SSNAPLAST` is taken from `zfs list -t snapshot` without `-s creation`
  (line 230). Hypothesis **rejected** 2026-12-06: default order is creation
  order. The real bug was choosing the newest snapshot rather than the newest
  common one (fixed in 2.0.0).
- No lock (`flock`): a slow run can overlap the next cron run. **Inferred**.

### Confirmed in 2.0.0's cycle (2026-12-06)

- `zfs list -t snapshot -H -o name <ds>` lists in creation order, only that
  dataset's snapshots; the `@origin`-sorts-last hypothesis is **rejected**.
  2.0.0 uses `-s createtxg -d 1` anyway. **Verified** (ZFS 2.3.9).
- `zfs recv -u -e -x mountpoint -x canmount -x sharenfs -x sharesmb -o
  readonly=on` works for full and incremental streams, zvol and filesystem,
  on ZFS 2.2.12 and 2.3.9, including an incremental into a dataset received
  by 1.0.0's plain `recv -ev`. For zvols, `-x` of filesystem-only properties
  prints "does not apply to datasets of this type" and exits 0. **Verified**.
- ZZ-1 is real: 1.0.0's `zfs recv -ev` of a `-p` filesystem stream with a
  local `mountpoint` mounted it at that path, read-write, on the target.
  **Verified** (ZFS 2.3.9).
- With `recv -e` the received dataset is `DZPOOL/SHOSTFQDN/<last element of
  SZVOL>`. **Verified**.
- 1.0.0 used the newest source snapshot as the incremental base: one failed
  ship, or anyone's manual snapshot, broke every later run. 2.0.0 matches GUIDs.
  **Verified** (unit tests on 1.0.0).
- 1.0.0's tag had spaces, so journald recorded `SYSLOG_IDENTIFIER=logger`
  and `journalctl -t` found nothing. **Verified** EL10. Renamed in D4; the
  unit test "every message is logged with the tag ozo-znap-and-zhip" fails
  on the old tag.
- `logger` and `flock` come from `util-linux-core` on EL10; the spec requires
  them by path. `/etc/cron.d` belongs to `cronie`. EL10 `%{dist}` is `.el10`.
  **Verified**.
- A 1.0.0-received *filesystem* that was mounted read-write may have been
  modified (atime), which makes the next incremental fail without `-F`; 2.0.0
  makes received datasets read-only. Repair: `zfs rollback -r` to the newest
  received snapshot. **Inferred** (the rollback repair is Verified in the
  integration test).
- A clone of a received snapshot pins it: pruning fails and the run exits 1
  until the clone is destroyed or promoted. **Verified** (integration).

## ZFS delegation for an unprivileged source user (2026-12-07)

All **Verified** 2026-12-07 on ZFS 2.2.12 (AlmaLinux 10) and 2.3.9 (Debian
13), as a local user with `runuser` and over SSH; no difference between the
two versions was found.

- `zfs allow -u U snapshot,send,destroy,mount POOL/ZVOL` is enough for
  everything the script does: `zfs snapshot`, `zfs send -p` (full and `-i`;
  no extra property permissions needed for `-p`), `zfs list` (needs no
  permission), and `zfs destroy POOL/ZVOL@snap`.
- `snapshot` works without `mount`, although zfs-allow(8) says it needs it;
  `destroy` of a snapshot fails ("permission denied") without `mount`.
- Delegated `destroy` also allows `zfs destroy -r POOL/ZVOL`: the zvol and all
  its snapshots. This is why the forced-command guard is needed; the
  integration test asserts it, so a ZFS that tightens it would be noticed.
- Without the grant on another dataset, `snapshot`, `destroy` and `send` of it
  are refused; `create`, `set`, `rollback`, `hold` and `allow` on the zvol are
  refused; `zfs send -R` fails ("cannot hold: permission denied") because it
  takes holds.
- Snapshots made by root can be destroyed by the delegated user (pruning
  after moving a source from root works).
- `zfs` is `/usr/sbin/zfs` on both; a non-root user's PATH on Debian lacks
  `/usr/sbin` (`command -v zfs` still found `/usr/bin/zfs` there), so the guard
  sets its own PATH.
- OpenSSH with `restrict`: `ssh -tt` to the forced-command key fails with
  "PTY allocation request failed" and exit 255 before the command runs; no
  command at all reaches the guard with an empty `SSH_ORIGINAL_COMMAND`
  (refused).
- An EL10 source with SELinux enforcing accepts the key in
  `/home/<user>/.ssh/authorized_keys` of a `useradd --system --create-home`
  user (the README's steps) without relabelling: the home keeps
  `user_home_dir_t` after `chown root:root`, and `install -d` gives `.ssh`
  and the file `ssh_home_t`.
- **Root-owned home, `.ssh` and `authorized_keys`** (0755/0755/0644, the
  README's steps since PaulBlart's Z3) pass sshd's `StrictModes` on both
  VMs; the user can't append to the file or move `.ssh` (integration test).
  `userdel -r` then leaves the root-owned home behind, so the test teardown
  removes `/home/ozotest-zzsrc` itself.
- **`usermod -p '*'`** is what makes the key work without PAM: with a
  second sshd (`-o UsePAM=no -o Port=22999`, on 127.0.0.1), a `useradd`
  default (`!`, locked) account is refused ("User ... not allowed because
  account is locked"), and the same account with `*` logs in to the forced
  command. With `UsePAM yes` (the default) both work. **Verified** on both VMs.
- **`snapshot_limit` with delegation** (ZFS 2.2.12 and 2.3.9 alike): a limit
  of N lets the delegated user make snapshots up to N in all, then fails
  with "out of space" (misleading: the pool isn't full); root's snapshots
  count but root isn't bound (root went to N+1); the user can't change the
  limit (permission denied). The script needs SHISTORY + 1 at the moment
  before it prunes, so the README advises SHISTORY + 1 plus the
  administrator's own; the integration test runs whole cycles with
  `snapshot_limit=3` and SHISTORY=2. The reserve-dataset advice in the README
  (`reservation=` on an empty dataset) is standard ZFS, not tested here.

## Developed expertise

- The README's SSH steps are muddled (generate keys on the source, copy from
  the target; `ssh keygen` without hyphen). The working model is: root on the
  target has a key, and its public key is in root's `authorized_keys` on every
  source, unrestricted. That makes the target a root-on-every-source credential
  holder. **Verified** (README and `SUSER="root"` default); risk assessment for
  PaulBlart. Since 2026-12-07 (D6) the README recommends an unprivileged
  source user with delegation and a forced-command guard instead.
- `zfs send -p` carries dataset properties; for a filesystem dataset, received
  properties such as `mountpoint` apply on the target unless received with
  `-u` and overridden (`-x`/`-o`). A compromised source could use this
  against the target. **Verified** 2026-12-06 (ZZ-1; see above); fixed in 2.0.0.

## Hypotheses to test

- ~~`zfs list -t snapshot -H -o name <dataset>` lists only that dataset's
  snapshots in creation order.~~ **Verified** 2026-12-06 (see above).
- Under cronie, `${USER}` is set to `root`, which would hide the line-271 bug
  when `SUSER=root`. **Hypothesis**, now moot: 2.0.0 always uses `SUSER`.

## How `ozo-rpmbuild.sh` is used (the human, 2026-12-06)

- `ozo-rpmbuild.sh` is meant to be run on **each** RPMBuild VM (`OZO AlmaLinux 9
  RPMBuild` and `OZO AlmaLinux 10 RPMBuild`) to produce the RPM for that OS
  version. The packages are all `noarch`, so the OS version barely matters;
  building on each OS establishes the practice of building an RPM on a
  representative OS (the human, 2026-12-06).
- The human thinks they **download and extract the release `.tar.gz` from
  GitHub by hand** on the build host, then run the script from the extracted
  tree. **Unverified**: to check together with the human.
  The script itself only copies files from the current directory; it doesn't
  download anything.
- Consequences for changes to the script: it must work from an extracted
  release tarball, **with no `.git` directory** (so not `git archive`), and on
  both EL9 and EL10 (so `OSRELE`, hard-coded to 10 today, must be **determined at
  runtime**, for example from `rpm -E %{rhel}`; the human, 2026-12-06). Keep the human's steps working; if a change
  would alter them, raise it with the human first.
