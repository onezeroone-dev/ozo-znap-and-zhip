# OZO Znap and Zhip Installation, Configuration, and Usage
## Overview
OZO Znap and Zhip backs up ZFS volumes (zvols) from one or more _source_ (production) systems to a _target_ (backup) system. It runs on the target, takes a snapshot of each source zvol over SSH, ships it to the target with `zfs send` and `zfs receive`, and then removes the oldest snapshots on both sides. Because the target pulls from each source, the sources need no access to the target, and a source can sit on a network with a changing (dynamic) gateway address.

The script runs with no arguments, usually from cron. Each run reads the configuration files in `/etc/ozo-znap-and-zhip.conf.d` and runs one job per valid file. The first job for a source ships a full _origin_ snapshot; every later job ships only the changes since the newest snapshot that the source and the target have in common (an incremental snapshot). If the source zvol doesn't exist yet and the script connects as `root`, the script creates it.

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

### Upgrading to 2.0.0
> **Warning: snapshot pruning now works, and the first run after upgrading deletes snapshots.** Version 1.0.0 never pruned the target and only sometimes pruned the source. The first 2.0.0 run destroys every snapshot this script made beyond `SHISTORY` (source) and `DHISTORY` (target), oldest first. Check those settings in every configuration file before you upgrade.

Version 2.0.0 marks a large reworking rather than a break: existing configuration files keep working. It also changes this behaviour:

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
|SUSER|`root`|User name on the source: `root`, or an unprivileged user set up as in [Use an unprivileged user on the source](#use-an-unprivileged-user-on-the-source) (recommended).|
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
The target connects to each source as `SUSER` with an SSH key and no password. The key is made on the target and installed on each source. You can set up each source in one of two ways:

* **As `root`** (`SUSER="root"`): the simpler option, described in this section. The target's key logs in to each source as `root`, so anyone who gets `root` on the target, or a copy of its key, gets `root` on every source.
* **As an unprivileged user** (for example `SUSER="zfsbackup"`): the recommended option, described in [Use an unprivileged user on the source](#use-an-unprivileged-user-on-the-source). ZFS delegation lets that user snapshot, send and prune only the zvol it backs up, and a forced command refuses anything else, so a stolen key can't open a shell, destroy the zvol or touch any other dataset. It takes a few more steps on each source, and you create the zvol yourself.

On the _target_ system (as `root`), create a key if `root` doesn't have one yet, and show its public half:

```bash
ssh-keygen -t ed25519
cat /root/.ssh/id_ed25519.pub
```

For the `root` option, on each _source_ system (as `root`), add the target's public key to `/root/.ssh/authorized_keys` on one line, starting with these options, where `192.0.2.10` is the target's address. For an unprivileged user, skip this step: install the key as described in [Use an unprivileged user on the source](#use-an-unprivileged-user-on-the-source), then come back here to record the host key.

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

Then check, from the target, that the script's batch-mode connection works, logging in as the job's `SUSER` (`root` in this example). This prints nothing and exits with status 0 when the key and the host key both work:

```bash
ssh -o BatchMode=yes -p 22 root@host.example.com true
```

With the `root` option, the key still gives `root` on the target a `root` login on every source, so protect the target and its key accordingly.

### Use an unprivileged user on the source
This is the recommended setup. The target logs in to the source as an ordinary user, here called `zfsbackup`, instead of `root`. Two things limit what that user can do:

* **ZFS delegation** (`zfs allow`) lets the user snapshot, send and destroy snapshots of one zvol and nothing else. ZFS can't allow destroying a zvol's snapshots without also allowing destroying the zvol itself, which is why the forced command is needed too.
* **A forced command** in `authorized_keys` means that whatever the target asks to run, SSH runs a small guard script instead. The guard runs only the exact commands that `ozo-znap-and-zhip.sh` sends, only for the zvols you name, without a shell, and refuses everything else, including an interactive login, `zfs destroy` of the zvol itself, `zfs receive` and any other dataset.

Some risk remains. Through the commands the backup needs, a compromised target, or anyone with its key, can still do these things on the source:

* **Read the zvol's data**, by sending any of its snapshots.
* **Destroy any snapshot of the zvol**, including ones an administrator made, not only the script's own.
* **Make snapshots without limit.** Each snapshot keeps the blocks that were later overwritten, so many snapshots of a busy zvol can fill the pool, and a full pool stops everything on the source that writes to it. Limit the number with the `snapshot_limit` property (step 3), and keep space for the rest of the pool with reservations (see below).
* **Load the source's disks and network** with repeated sends.

It can't log in, run any other program, destroy or change the zvol itself, change the limit, or touch any other dataset.

Do these steps on each _source_ system, as `root`. The example backs up `source-pool/example` to a target at `192.0.2.10`; use your own names.

1. **Create the zvol yourself**, if it doesn't exist yet. The user isn't allowed to create datasets, so the script can't create the zvol in this setup. Use the same settings as `SCOMPRESSION`, `SDEDUP`, `SVOLBLOCKSIZE` and `SSIZE` in the job's configuration file:

    ```bash
    zfs create -s -o compression=on -o dedup=off -o volblocksize=64k -V 1GB source-pool/example
    ```

2. **Create the user**, with a home directory for its SSH key and `/bin/sh` as its shell (SSH needs a shell to start the forced command). Setting its password to `*` means no password can ever match, so the user can log in only with the key. That isn't the same as locking the account, which SSH would refuse on a source that doesn't use PAM (Pluggable Authentication Modules). The home directory belongs to `root`, so the user can't change anything in it:

    ```bash
    useradd --system --create-home --shell /bin/sh zfsbackup
    usermod -p '*' zfsbackup
    chown root:root ~zfsbackup
    chmod 0755 ~zfsbackup
    ```

3. **Delegate the ZFS permissions** for the zvol, and check them:

    ```bash
    zfs allow -u zfsbackup snapshot,send,destroy,mount source-pool/example
    zfs allow source-pool/example
    ```

    `snapshot` and `send` take and ship the snapshots; `destroy` prunes old ones, and ZFS also requires `mount` for that (it has no other effect on a zvol). Run `zfs allow` on the zvol, never on the pool, or the user gets these permissions on every dataset in it.

    Then limit the number of snapshots the user can make. Each run makes its new snapshot before it prunes, so allow at least `SHISTORY` + 1, plus any snapshots of the zvol that you keep yourself (they count too). With `SHISTORY=3`:

    ```bash
    zfs set snapshot_limit=4 source-pool/example
    ```

    The limit applies to the user, who can't change it, but not to `root`. A snapshot over the limit fails with the message "out of space", even though the pool isn't full. If runs fail with that message, check the count against the limit:

    ```bash
    zfs get snapshot_count,snapshot_limit source-pool/example
    ```

    The limit caps the number of snapshots, not the space they hold. To keep the rest of the source running if the pool fills anyway, give the datasets that must keep working a `reservation`, or keep an empty dataset as a reserve that you can release at once in an emergency. To create a 10 GB reserve:

    ```bash
    zfs create -o canmount=off -o mountpoint=none -o reservation=10G source-pool/reserve
    ```

    In an emergency, release the reserve to free that space at once (don't run this now):

    ```bash
    zfs set reservation=none source-pool/reserve
    ```

4. **Install the guard** as `/usr/local/sbin/ozo-znap-and-zhip-guard`, owned by `root` and not writable by anyone else. Copy the script below into that file exactly, then run `chown root:root /usr/local/sbin/ozo-znap-and-zhip-guard` and `chmod 0755 /usr/local/sbin/ozo-znap-and-zhip-guard`. It's the same on every source; the zvols it allows are given in `authorized_keys`.

    <!-- ozo-znap-and-zhip-guard: the tests extract the code block below and test it as it's written here -->
    ```sh
    #!/bin/sh
    # ozo-znap-and-zhip-guard: forced command for the OZO Znap and Zhip target's
    # SSH key on a source. Runs only the commands ozo-znap-and-zhip.sh sends,
    # only for the zvols named as arguments, and never runs a shell. Refused
    # commands are logged with the tag ozo-znap-and-zhip-guard.
    # In authorized_keys:
    #   command="/usr/local/sbin/ozo-znap-and-zhip-guard POOL/ZVOL [POOL/ZVOL ...]"

    # No filename expansion, and a fixed PATH (zfs is in /usr/sbin or /sbin)
    set -f
    PATH=/usr/sbin:/usr/bin:/sbin:/bin
    export PATH
    ALLOWED="$*"
    CMD="${SSH_ORIGINAL_COMMAND:-}"

    # Refuse the command: say so to the target, log it here, and exit 1. Both
    # get a copy with every byte that isn't printable ASCII (newlines, escape
    # sequences) replaced by "?", cut to 200 characters, so a client can't
    # forge log lines or send terminal escapes
    refuse() {
        SHOWN="$(printf '%s' "${CMD}" | LC_ALL=C tr -c '[:print:]' '?' | LC_ALL=C cut -c 1-200)"
        echo "ozo-znap-and-zhip-guard: refused: ${SHOWN}" >&2
        logger -p auth.warning -t ozo-znap-and-zhip-guard -- "refused: ${SHOWN}" 2> /dev/null
        exit 1
    }

    # Return 0 if $1 is one of the allowed zvols
    is_dataset() {
        for D in ${ALLOWED}; do
            [ "$1" = "${D}" ] && return 0
        done
        return 1
    }

    # Return 0 if $1 is one snapshot (ZVOL@NAME) of an allowed zvol
    is_snapshot() {
        case "$1" in
            *,* | *@ | *@*@*) return 1 ;;
            *@*) is_dataset "${1%@*}" ;;
            *) return 1 ;;
        esac
    }

    # Refuse an empty command and any character the script never sends, which
    # rules out quotes, shell syntax, wildcards, tabs and newlines
    case "${CMD}" in
        '' | *[!A-Za-z0-9_.:@/,\ -]*) refuse ;;
    esac
    [ -n "${ALLOWED}" ] || refuse

    # Split the command into words at spaces; no shell ever parses it
    IFS=' '
    # shellcheck disable=SC2086 # splitting into words is intended
    set -- ${CMD}

    # Allow only these commands, by number of words and exact form
    case "$#:$*" in
        '1:true' | '3:command -v zfs') ;;
        '6:zfs list -H -o name '*) is_dataset "$6" || refuse ;;
        '8:zfs list -H -o name -t snapshot '*@origin) is_dataset "${8%@origin}" || refuse ;;
        '12:zfs list -H -t snapshot -o name,guid -s createtxg -d 1 '*) is_dataset "${12}" || refuse ;;
        '3:zfs snapshot '* | '3:zfs destroy '*) is_snapshot "$3" || refuse ;;
        '4:zfs send -p '*) is_snapshot "$4" || refuse ;;
        '6:zfs send -p -i '*) { is_snapshot "$5" && is_snapshot "$6" && [ "${5%@*}" = "${6%@*}" ]; } || refuse ;;
        *) refuse ;;
    esac

    # Run the allowed command as its words, without a shell
    "$@"
    ```

5. **Install the target's key** for the user, on one line in `~zfsbackup/.ssh/authorized_keys`, starting with these options. Name the zvol after the guard; to back up several zvols from this source, name them all, separated by spaces (and delegate the permissions on each). The `.ssh` directory and the file belong to `root`, and only `root` can write to them, so the user can't add a key or remove the forced command. SSH's `StrictModes` check accepts files owned by `root`:

    ```bash
    install -d -m 0755 -o root -g root ~zfsbackup/.ssh
    printf '%s\n' 'restrict,from="192.0.2.10",command="/usr/local/sbin/ozo-znap-and-zhip-guard source-pool/example" ssh-ed25519 AAAA... root@target.example.com' >> ~zfsbackup/.ssh/authorized_keys
    chown root:root ~zfsbackup/.ssh/authorized_keys
    chmod 0644 ~zfsbackup/.ssh/authorized_keys
    ```

    Replace `ssh-ed25519 AAAA... root@target.example.com` with the target's public key (`cat /root/.ssh/id_ed25519.pub` on the target). If the source's `sshd_config` has `AllowUsers` or `AllowGroups`, add the user there.

6. **Set `SUSER="zfsbackup"`** in the job's configuration file on the target. Then record the source's host key and check the connection as described in [Set up SSH](#set-up-ssh), using `zfsbackup@host.example.com` in the check. The check runs `true`, which the guard allows.

The guard logs every command it refuses to the source's system log. If a run fails with `refused` in the target's log, look on the source:

```bash
journalctl -t ozo-znap-and-zhip-guard --since today
```

**Moving an existing source from `root`:** follow the steps above (the zvol already exists, so skip step 1), set `SUSER` in the job's configuration file, check that the next run succeeds, and then remove the target's key from `/root/.ssh/authorized_keys` on the source. The snapshots the script made as `root` stay, and the user prunes them like its own.

**Restoring** to the source needs `zfs receive`, which the guard refuses. Send a snapshot back with your own administrator access to the source, as described in [Send a snapshot back to a source](#send-a-snapshot-back-to-a-source).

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

The tests in `tests/integration/delegated-source.bats` also set up an unprivileged source as described in [Use an unprivileged user on the source](#use-an-unprivileged-user-on-the-source), with the guard taken from this README. On the source, they create a user named `ozotest-zzsrc` and install the guard as `/usr/local/sbin/ozotest-zz-guard`, and remove both afterwards. For the user's key, they install the target's `root` public key, `/root/.ssh/id_ed25519.pub`, unless `OZO_ZZ_TARGET_PUBKEY` names another file. The unit tests in `tests/unit/source-guard.bats` test the same guard with stubs.

The package test builds this tree's RPM and the 1.0.0 RPM, installs 1.0.0, upgrades it, removes it and installs it fresh, checking that operators' changes are kept. It builds the new RPM in a scratch tree with a group-writable default ACL (access control list), as the build hosts have, and checks that the documentation and licence directories still come out mode 0755. It installs a real package, so run it as `root` only on a disposable Enterprise Linux machine with ZFS and `setfacl` (from the `acl` package) installed. It also needs an extracted copy of the `v1.0.0` tag on that machine. From a git clone, this copies one to `/var/tmp` on the test machine over SSH. On Windows, keep `core.autocrlf=false` as shown, or Git gives the files CRLF line endings, which `rpmbuild` and `bash` reject:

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
This project was developed with Claude (Anthropic) through Claude Code, working as a consultant alongside the agents Linny (Linux and ZFS code review, fixes, tests and the unprivileged-source setup), PaulBlart (security review), Lawra (licensing review), Commela (comments and documentation) and Contesta (test audit). The consultant and the agents are all Claude, run with different instructions. The maintainer, Andy Lievertz, directed and reviewed all of this work and remains responsible for it.
