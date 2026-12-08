# OZO Znap and Zhip Change Log

## 2.0.1 (2026-12-07)

Package only: the documentation and licence directories
(`/usr/share/doc/ozo-znap-and-zhip`, `/usr/share/licenses/ozo-znap-and-zhip`)
are now always mode 0755. A 2.0.0 RPM built where the build tree had a default
ACL (access control list) gave them mode 0775 instead. The script's behaviour
and its configuration are unchanged.

## 2.0.0 (2026-12-07)

Version 2.0.0 marks a large reworking of the script and its package rather
than a break with 1.0.0: existing configuration files keep working, subject to
the changes described below.

> **Upgrade warning: snapshot pruning now works, and the first run after
> upgrading deletes snapshots.** In 1.0.0, pruning never ran on the target and
> only sometimes on the source, so both may hold far more snapshots than
> `SHISTORY` and `DHISTORY` allow. The first run after upgrading destroys every
> snapshot made by this script beyond those numbers, oldest first. **Before you
> upgrade,** check `SHISTORY` and `DHISTORY` in every file in
> `/etc/ozo-znap-and-zhip.conf.d`, and raise them (or copy the snapshots you
> want to keep elsewhere) if you rely on the extra history. List what you have
> now with `zfs list -t snapshot -o name,creation <pool>/<source host>/<zvol>`
> on the target and `zfs list -t snapshot -o name,creation <pool>/<zvol>` on
> each source.

**Security fixes:** this release fixes security weaknesses found in a review of
1.0.0 (see "Security hardening" below). The most serious let a compromised
source host use its snapshot stream to mount files over system directories on
the backup target, and 1.0.0's target pruning could destroy snapshots of an
unrelated local dataset. Everyone running 1.0.0 should upgrade, after following
the upgrade warning above. The upgrade doesn't change the `authorized_keys`
files on your sources, so on an existing install edit each source's
`/root/.ssh/authorized_keys` by hand to start the target's key line with
`restrict,from="<target address>"` (see "Set up SSH" in the README).

Fixes:

- Target pruning now prunes the received zvol (`DZPOOL/SHOSTFQDN/<zvol>`). It
  used to list a local dataset named like the source's (`SZPOOL/SZVOL`), which
  could have destroyed snapshots of an unrelated dataset on the target.
- Pruning compares counts as numbers (it compared them as text, so 10 was "less
  than" 3), and source pruning connects as `SUSER` instead of the user running
  the script.
- Pruning only removes snapshots this script made (`@origin` and
  `@<SHOSTFQDN>-YYYYmmdd-HHMMSS`); other snapshots on the source or target are
  left alone. A snapshot that can't be destroyed (for example because a clone
  depends on it) is logged and makes the run fail.
- Failures are reported: the exit status is 1 when any job fails (it was always
  0), messages that were never logged now are, and the output of `zfs` and
  `ssh` goes to the system log instead of a file named `1` in the working
  directory.
- The incremental base is now the newest snapshot that the source and the
  target both have. A single failed transfer, or a snapshot made on the source
  by someone else, no longer breaks every later run.
- A source zvol that already has snapshots but has no copy on the target gets
  its full `@origin` copy (1.0.0 skipped it, and every incremental failed).
- Settings no longer carry over from one configuration file to the next, and a
  configuration without `SSHPORT` uses port 22.
- A lock stops two runs from overlapping; the second exits 1.
- **Behaviour change:** the system log tag is now `ozo-znap-and-zhip`, so
  `journalctl -t ozo-znap-and-zhip` finds the messages. The old tag,
  `OZO Znap and Zhip`, contained spaces, which `journalctl -t` can't match;
  change any monitoring that searches for it.

Security hardening (see the 2026-12-06 security review):

- `zfs receive` no longer mounts what it receives, ignores the source's
  `mountpoint`, `canmount`, `sharenfs` and `sharesmb` properties, and makes the
  received dataset read-only (`readonly=on`), so a compromised source can't use
  its stream to mount files over the target's system directories. A newly
  created `DZPOOL/SHOSTFQDN` is created with `canmount=off` and
  `mountpoint=none`; existing ones are left as they are. **Behaviour change:**
  a received *filesystem* (not zvol) is no longer mounted automatically, and
  received datasets are read-only. To work with a backup, clone a snapshot (see
  the README).
- Configuration files are run as code by root, so a file (or the directory)
  that isn't owned by root, or that group or others can write to, is now
  refused with an error in the log. **Behaviour change:** fix the owner and mode
  (`chown root:root`, `chmod 0640`) of any such file.
- Every setting is checked against a strict pattern before anything runs, and
  `SHISTORY` and `DHISTORY` must be at least 1.
- **New, recommended setup (documentation only; existing setups keep
  working):** the target can log in to each source as an unprivileged user
  instead of `root`. Two things limit the target's key to snapshotting,
  sending and pruning the zvols it backs up: ZFS delegation
  (`zfs allow ... snapshot,send,destroy,mount` on the zvol), and a forced
  command in `authorized_keys` that runs a short guard script given in the
  README. The key can't open a shell, destroy the zvol itself or touch any
  other dataset. In this setup you create the zvol yourself. The README lists
  what a compromised target can still do on the source, and how
  `snapshot_limit` and reservations limit it; see [Use an unprivileged user
  on the source](README.md#use-an-unprivileged-user-on-the-source). The
  script itself is unchanged; set `SUSER` to the new user.

Packaging:

- Declares its real dependencies (`zfs`, `openssh-clients`, `cronie`,
  `util-linux` for `logger` and `flock`), owns
  `/etc/ozo-znap-and-zhip.conf.d` (now mode 0750), ships the licence
  (`License: GPL-2.0-only`) and the README.
- `ozo-rpmbuild.sh` detects the Enterprise Linux release at run time, builds in
  a private temporary directory, and stops with a non-zero exit status at the
  first failure.
- New automated tests: `bats tests/unit` (no ZFS or network needed) and
  `OZO_ZZ_INTEGRATION=1 bats tests/integration` (real ZFS on two disposable
  machines, with the source reached as `root` and as an unprivileged user).

Unchanged: configuration file format, the cron schedule, snapshot names
(including the `Europe/London` time stamp), and creating a missing source zvol
(when connecting as `root`).

## Earlier releases

|Date|Version|Comment|
|----|-------|-------|
|2023-Mar-6|1.0.0|Initial release.|
