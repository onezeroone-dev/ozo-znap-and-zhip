# OZO Znap and Zhip Installation, Configuration, and Usage
## Overview
OZO Znap and Zhip backs up ZFS volumes (zvols) from one or more _source_ (production) systems to a _target_ (backup) system. It runs on the target, takes a snapshot of each source zvol over SSH, ships it to the target with `zfs send` and `zfs receive`, and then removes the oldest snapshots on both sides. Because the target pulls from each source, the sources need no access to the target, and a source can sit on a network with a changing (dynamic) gateway address.

The script runs with no arguments, usually from cron. Each run reads the configuration files in `/etc/ozo-znap-and-zhip.conf.d` and runs one job per valid file. The first job for a source ships a full _origin_ snapshot; every later job ships only the changes since the newest snapshot that the source and the target have in common (an incremental snapshot). If the source zvol doesn't exist yet, the script creates it.

It's written for system administrators who run ZFS on Enterprise Linux.

## Prerequisites
* A _target_ system running AlmaLinux, Red Hat Enterprise Linux or Rocky Linux 9 or 10, with ZFS, the SSH client and a ZFS pool (zpool) to hold the received snapshots.
* One or more _source_ systems with ZFS and a zpool that holds, or will hold, the zvol to back up. Any Linux with ZFS and an SSH server can be a source.

## Installation
To install this script on the target system, first register the One Zero One repository.

### AlmaLinux 10, Red Hat Enterprise Linux 10, Rocky Linux 10 (RPM)
```bash
rpm -Uvh https://repositories.onezeroone.dev/el/10/noarch/onezeroone-release-latest.el10.noarch.rpm
rpm --import /etc/pki/rpm-gpg/RPM-GPG-KEY-ONEZEROONE
dnf repolist
dnf -y install ozo-znap-and-zhip
```

### AlmaLinux 9, Red Hat Enterprise Linux 9, Rocky Linux 9 (RPM)
```bash
rpm -Uvh https://repositories.onezeroone.dev/el/9/noarch/onezeroone-release-latest.el9.noarch.rpm
rpm --import /etc/pki/rpm-gpg/RPM-GPG-KEY-ONEZEROONE
dnf repolist
dnf -y install ozo-znap-and-zhip
```

### Debian
There's no Debian package yet. A Debian system can still be a _source_.

### Upgrading to 1.0.1
> **Warning: snapshot pruning now works, and the first run after upgrading deletes snapshots.** Version 1.0.0 never pruned the target and only sometimes pruned the source. The first 1.0.1 run destroys every snapshot this script made beyond `SHISTORY` (source) and `DHISTORY` (target), oldest first. Check those settings in every configuration file before you upgrade.

Version 1.0.1 also changes this behaviour:

* Configuration files must be owned by `root` and not writable by group or others; other files are refused.
* Received datasets are read-only and never mounted on the target.
* The exit status is 1 when any job fails.

Upgrading the package doesn't change the `authorized_keys` files on your sources; to add the restrictions described in [Set up SSH](#set-up-ssh), edit each source yourself. See the [change log](CHANGELOG.md) for everything that changed, including the security fixes.

## Configuration
### Configure Znap and Zhip jobs
Using `/etc/ozo-znap-and-zhip.conf.d/ozo-znap-and-zhip-host.conf.example` as a template, create one configuration file in `/etc/ozo-znap-and-zhip.conf.d` for each source zvol. The file name must end in `conf`, for example `host.example.com.conf`. The script runs each file as code, as `root`, so the file must be owned by `root` and not writable by group or others (for example `chmod 0640`); other files are refused.

|Variable|Example value|Description|
|--------|-------------|-----------|
|SSHPORT|`22`|SSH port on the source. Optional; the default is 22.|
|SUSER|`root`|User name on the source.|
|SHOSTFQDN|`host.example.com`|Fully qualified domain name of the source. It also names the target dataset that holds this source's snapshots.|
|SZPOOL|`source-pool`|Name of the zpool on the source.|
|SZVOL|`example`|Name of the zvol on the source.|
|SCOMPRESSION|`on`|Compression setting for the zvol, such as `on` or `off`. Used only when the script creates the zvol.|
|SDEDUP|`off`|Deduplication setting for the zvol, such as `on` or `off`. Used only when the script creates the zvol.|
|SVOLBLOCKSIZE|`64k`|Block size of the zvol, with its unit. Used only when the script creates the zvol.|
|SSIZE|`1GB`|Size of the zvol, with its unit (such as MB, GB or TB). Used only when the script creates the zvol.|
|SHISTORY|`3`|Number of snapshots to keep on the source. At least 1.|
|DZPOOL|`target-pool`|Name of the zpool on the target.|
|DHISTORY|`180`|Number of snapshots to keep on the target. At least 1.|

Each run makes one snapshot, so at the default schedule of one run a day, `SHISTORY` and `DHISTORY` count days: the example keeps 3 days of snapshots on the source and 180 days (about six months) on the target. If you run the script more often, the same numbers cover a shorter time.

The target keeps each source's snapshots in `DZPOOL/SHOSTFQDN/<zvol name>`, for example `target-pool/host.example.com/example`. Snapshots are named `@origin` (the first full copy) and `@SHOSTFQDN-YYYYmmdd-HHMMSS`, with the time in the Europe/London time zone. Pruning removes only snapshots with these names; snapshots you make yourself are left alone.

### Configure cron
Modify `/etc/cron.d/ozo-znap-and-zhip` to suit your scheduling needs. The default configuration runs `ozo-znap-and-zhip.sh` every day at 5:00am. A run that starts while another is still running logs an error and exits without doing anything.

### Set up SSH
The target connects to each source as `SUSER` with an SSH key and no password. The key is made on the target and installed on each source.

On the _target_ system (as `root`), create a key if `root` doesn't have one yet, and show its public half:

```bash
ssh-keygen -t ed25519
cat /root/.ssh/id_ed25519.pub
```

On each _source_ system (as `root`), add the target's public key to `/root/.ssh/authorized_keys` on one line, starting with these options, where `192.0.2.10` is the target's address:

```text
restrict,from="192.0.2.10" ssh-ed25519 AAAA... root@target.example.com
```

`restrict` turns off port forwarding, agent forwarding and the terminal for this key, and `from=` accepts the key only from the target, so a copy of the key is of less use to anyone who steals it. If the source allows `root` to log in with a password, `ssh-copy-id root@host.example.com` (run on the target) installs the key too; add the options to the line it writes afterwards.

The script connects in batch mode and can't accept an unknown host key itself, so record each source's host key on the target first. Fetch the key without logging in, and show its fingerprint. Use the same host name as `SHOSTFQDN` in the job's configuration file, and the source's SSH port (`SSHPORT`) after `-p`:

```bash
KEYFILE="$(mktemp)"
ssh-keyscan -p 22 -t ed25519 host.example.com > "${KEYFILE}"
ssh-keygen -lf "${KEYFILE}"
```

On the _source_, show the fingerprint of its own host key:

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

Compare the two `SHA256:` fingerprints. If they don't match, don't add the key; find out why first, because a mismatch can mean that something is intercepting the connection. If they match, add the key to `root`'s known hosts on the target:

```bash
cat "${KEYFILE}" >> /root/.ssh/known_hosts
rm -f "${KEYFILE}"
```

Then check, from the target, that the script's batch-mode connection works. This prints nothing and exits with status 0 when the key and the host key both work:

```bash
ssh -o BatchMode=yes -p 22 root@host.example.com true
```

The key still gives `root` on the target a `root` login on every source, so protect the target and its key accordingly.

## Usage
```bash
/usr/sbin/ozo-znap-and-zhip.sh
```

The script takes no arguments; cron runs it as described in [Configure cron](#configure-cron). It must run as `root`.

The exit status is 0 when every job succeeds and 1 when any job fails, when another run holds the lock, or when the script isn't run as `root`.

Messages go to the system log with facility `local0` and the tag `ozo-znap-and-zhip`, along with the output of `zfs` and `ssh`. Find them with `journalctl -t`:

```bash
journalctl -t ozo-znap-and-zhip --since today
```

Version 1.0.0 used the tag `OZO Znap and Zhip`, which `journalctl -t` can't find because of the spaces; if your monitoring searches for it, change it to `ozo-znap-and-zhip`.

## Restore
The received copy of each zvol on the target is read-only and isn't mounted, so restore from one of its snapshots. List them with:

```bash
zfs list -t snapshot -o name,creation target-pool/host.example.com/example
```

### Restore on the target with a clone
A clone is a writable copy of a snapshot that uses no extra space until it changes. It appears as a block device under `/dev/zvol/`, which you can mount, copy from or attach to a virtual machine:

```bash
zfs clone target-pool/host.example.com/example@host.example.com-20261206-050001 target-pool/restore-example
ls -l /dev/zvol/target-pool/restore-example
```

While the clone exists, ZFS won't destroy the snapshot it was made from, so pruning fails and every run exits 1. When you've finished, destroy the clone:

```bash
zfs destroy target-pool/restore-example
```

If you want to keep the clone, `zfs promote target-pool/restore-example` makes it independent instead; this moves the snapshot, and any older snapshots, from the received zvol to the clone, where pruning no longer reaches them.

### Send a snapshot back to a source
From the target, send a snapshot to the source under a new name, so the zvol in use isn't touched:

```bash
zfs send target-pool/host.example.com/example@host.example.com-20261206-050001 | ssh root@host.example.com zfs recv source-pool/example-restored
```

The restored zvol appears on the source as `/dev/zvol/source-pool/example-restored`. Copy what you need from it, or replace the original with it once nothing is using the original.

### Repair a broken chain
Each run ships only the changes since the newest snapshot that both sides have, so the chain of snapshots has to stay intact.

If the receive fails because the target's copy has changed since the last receive (for example, someone made it writable, or a filesystem received by version 1.0.0 was mounted), roll the target's copy back to its newest snapshot from this script. This destroys any newer snapshots of that zvol on the target.

```bash
zfs rollback -r target-pool/host.example.com/example@host.example.com-20261206-050001
zfs set readonly=on target-pool/host.example.com/example
```

If the log says the source and the target "have no snapshot in common", the source no longer has any snapshot the target has, and no incremental send is possible. Start a new chain: rename the target's copy, and the next run ships a new full copy. The renamed copy keeps its history, but the script no longer prunes it; destroy it yourself when you no longer need it. The target needs enough free space for a second full copy.

```bash
zfs rename target-pool/host.example.com/example target-pool/host.example.com/example-20261206
```

## Monitoring
A backup that fails silently is found only when you need it, so watch these:

* **Failed runs.** Look for errors from the last day:

    ```bash
    journalctl -t ozo-znap-and-zhip -p err --since yesterday
    ```

    A run that failed logs `Finished with errors.` Your monitoring system can alert on that line, or on the exit status if it runs the script itself.
* **Space per source.** A quota on each source's dataset on the target stops one source from filling the pool and stopping every other source's backups. The quota counts the received zvol and all its snapshots; when it's reached, that source's receives fail.

    ```bash
    zfs set quota=500G target-pool/host.example.com
    ```

* **Pool health and capacity.** Scrub the target pool regularly (for example monthly) to find damaged data while the source still has a good copy, and keep the pool below about 80% full. The ZFS Event Daemon (ZED, the `zfs-zed` service) can email you about pool errors; set `ZED_EMAIL_ADDR` in `/etc/zfs/zed.d/zed.rc`.

    ```bash
    zpool scrub target-pool
    zpool list -o name,size,capacity,health target-pool
    ```

## Testing
The unit tests need `bash`, `bats`, `bats-support`, `bats-assert` and `shellcheck`. They run on any Linux machine as any user, with no ZFS and no network, because ZFS, SSH and the other system commands are replaced by stubs (stand-in scripts that record how they were called):

```bash
bats tests/unit
```

The integration tests send, receive, prune and restore with real ZFS between two disposable machines, and run only when asked. Run them as `root` on a disposable _target_ that can connect with SSH as `root`, with keys, to a disposable _source_. Each test creates and destroys its own file-backed pools named `ozotest-zz-i*`. Never run them against real pools.

```bash
OZO_ZZ_INTEGRATION=1 OZO_ZZ_SOURCE_HOST=<source host> bats tests/integration
```

With the variable set, a missing prerequisite (such as not running as `root`, or a test pool name already taken) fails the tests instead of skipping them, so a run that tested nothing can't pass.

The package test builds this tree's RPM and the 1.0.0 RPM, installs 1.0.0, upgrades it, removes it and installs it fresh, checking that operators' changes are kept. It installs a real package, so run it as `root` only on a disposable Enterprise Linux machine with ZFS installed. It also needs an extracted copy of the `v1.0.0` tag on that machine. From a git clone, this copies one to `/var/tmp` on the test machine over SSH. On Windows, keep `core.autocrlf=false` as shown, or Git gives the files CRLF line endings, which `rpmbuild` and `bash` reject:

```bash
git -c core.autocrlf=false archive --prefix=ozotest-zz-v1.0.0/ v1.0.0 | ssh root@test-host.example.com 'tar -C /var/tmp -xf -'
```

Then, on the test machine, from the root of this tree:

```bash
OZO_ZZ_PACKAGE_TEST=1 bash tests/package/install-upgrade-remove.sh /var/tmp/ozotest-zz-v1.0.0
```

To build an unsigned test RPM in a scratch tree on an Enterprise Linux machine, without touching `/srv/rpmbuild` or needing the signing key, set two variables that the build hosts leave unset:

```bash
OZO_RPMBUILD_TOPDIR=/var/tmp/rpmbuild-test OZO_RPMBUILD_NOSIGN=1 bash ozo-rpmbuild.sh
```

## Notes
* [Change log](CHANGELOG.md)
* [Security policy](SECURITY.md): how to report a security problem.
* Please visit [One Zero One](https://onezeroone.dev) to learn more about my other work.

## License
Copyright (C) 2023-2026 Andy Lievertz.

This script is free software, released under the [GNU General Public License, version 2](LICENSE) only (SPDX: `GPL-2.0-only`). It comes with no warranty, to the extent permitted by law; see sections 11 and 12 of the licence.

## Trademarks
ZFS and OpenZFS are trademarks of their respective owners. Red Hat and Red Hat Enterprise Linux are trademarks or registered trademarks of Red Hat, Inc. or its subsidiaries in the United States and other countries. AlmaLinux is a trademark of the AlmaLinux OS Foundation. Rocky Linux is a trademark of the Rocky Enterprise Software Foundation. Debian is a registered trademark owned by Software in the Public Interest, Inc. Linux® is the registered trademark of Linus Torvalds in the U.S. and other countries. Claude and Claude Code are trademarks of Anthropic. This project isn't affiliated with, sponsored by or endorsed by any of these organisations; their names are used only to identify the software that the script works with or was built with.

## Acknowledgements
This project was developed with Claude (Anthropic) through Claude Code, working as a consultant alongside the agents Linny (Linux and ZFS code review, fixes and tests), PaulBlart (security review), Lawra (licensing review), Commela (comments and documentation) and Contesta (test audit). The consultant and the agents are all Claude, run with different instructions. The maintainer, Andy Lievertz, directed and reviewed all of this work and remains responsible for it.
