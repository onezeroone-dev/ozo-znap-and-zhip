# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

Line numbers refer to `ozo-znap-and-zhip.sh` version 1.0.0 as read on 2026-12-04.

## Environment and commands

- **No automated test suite exists**, so there is no test command yet. This is
  critical under the global testing standard; see M4 in [PLAN.md](PLAN.md).
  **Verified**: repo file listing 2026-12-04 shows no tests.
- Target platform: AlmaLinux, RHEL and Rocky Linux 9 and 10, installed from the
  One Zero One repository (`dnf -y install ozo-znap-and-zhip`). Debian packaging
  is "PENDING". **Verified**: README.
- Build: `ozo-rpmbuild.sh` runs on an EL build host with an `/srv/rpmbuild`
  tree, `rpmlint`, `rpmbuild` and a signing key, from the repo root. It has no
  shebang and uses `[[ ]]`, so it must be run with `bash ozo-rpmbuild.sh`.
  `OSRELE` is hard-coded to `10`, so on an EL9 host the `rpm --addsign` path
  (`...el10.noarch.rpm`) would not match the built file. **Verified** (lines
  5 and 15); the EL9 effect is **Inferred**.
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
- Logging: `logger -p local0.<level> -t "OZO Znap and Zhip"`, so messages land
  in the journal and `/var/log/messages`. **Verified**: line 27.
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
  (line 230). **Hypothesis**: if the default order is by name, `@origin` could
  sort after host-named snapshots; test, and add `-s creation` either way.
- No lock (`flock`): a slow run can overlap the next cron run. **Inferred**.

## Developed expertise

- The README's SSH steps are muddled (generate keys on the source, copy from
  the target; `ssh keygen` without hyphen). The working model is: root on the
  target has a key, and its public key is in root's `authorized_keys` on every
  source, unrestricted. That makes the target a root-on-every-source credential
  holder. **Verified** (README and `SUSER="root"` default); risk assessment for
  PaulBlart.
- `zfs send -p` carries dataset properties; for a filesystem dataset, received
  properties such as `mountpoint` apply on the target unless received with
  `-u` and overridden (`-x`/`-o`). A compromised source could use this
  against the target. **Hypothesis**: test in the M4 VM, and for PaulBlart.

## Hypotheses to test

- `zfs list -t snapshot -H -o name <dataset>` lists only that dataset's
  snapshots in creation order. **Hypothesis**: check in the throwaway ZFS VM.
- Under cronie, `${USER}` is set to `root`, which would hide the line-271 bug
  when `SUSER=root`. **Hypothesis**: check `env` from a cron job on EL9.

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
