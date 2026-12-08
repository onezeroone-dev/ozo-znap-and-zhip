# Security review: ozo-znap-and-zhip (2026-12-06)

Reviewer: PaulBlart. Branch `development`, script version 1.0.0. Reading-only
review; no lab machines used. Line numbers refer to `ozo-znap-and-zhip.sh`
unless another file is named.

## Scope and method

- Read in full: `ozo-znap-and-zhip.sh`, `ozo-znap-and-zhip` (cron),
  `ozo-znap-and-zhip-host.conf.example`, `ozo-znap-and-zhip.spec`,
  `ozo-rpmbuild.sh`, `README.md`, `agents-documentation/KNOWLEDGE.md`, the
  onboarding plan's section 2.4.
- Ran: `shellcheck` 0.10.0 (WSL Debian), `-S warning`: exit 1. Security-relevant
  hits: SC2261/SC2210 at line 375 (the `2&>1` redirect), SC2045 at line 315.
- Ran: the `2&>1` construct in a local Bash: confirmed it passes `2` as an
  argument and writes stdout and stderr to a file named `1` in the working
  directory. **Verified.**
- Ran: `git log --all -p` grep for passwords, tokens and private keys: nothing.
  gitleaks isn't installed.
- Ran: `gh api repos/onezeroone-dev/ozo-znap-and-zhip/private-vulnerability-reporting`:
  `false`. The repo is public and has no `SECURITY.md`.
- Not checked: behaviour against real OpenZFS (no ZFS VM); OpenZFS CVEs (the
  version comes from the distribution or zfs-release and isn't pinned here).

## Threat model

- **Assets:** every source host's data (zvols), root on every source, root on
  the backup target, and the backup history itself.
- **Trust today:** root on the target holds an unrestricted key into root on
  every source (README, `SUSER="root"`). The target also processes a
  `zfs send` stream produced by each source.
- **Attackers worth modelling:** (1) someone who gains root on one source
  host (a web app compromise plus a local escalation, say); (2) someone who
  gains root on the backup target; (3) a local user on the RPM build host.
- **The pull model is a strength:** sources hold no credentials for the
  target, so ransomware on a source can't delete its own backup history. Keep it.

## Findings

### ZZ-1 High: a compromised source can take over the backup target through the receive stream

- **Where:** line 159 (`... | zfs recv -ev ${DZPOOL}/${DZFOLDER}`), with
  `zfs send -p` at lines 205 and 239; the parent dataset is created at line 53
  with default properties.
- **Weakness:** CWE-20 / CWE-829: untrusted data (the stream) processed as root
  without restricting what it may set.
- **Attack:** root on a source doesn't have to run `zfs send` honestly; the
  SSH command's stdout is just bytes. It can return a crafted *filesystem*
  stream (the target doesn't check it got a zvol) with received properties
  such as `mountpoint=/root` or `mountpoint=/etc/cron.d`, `canmount=on`, or
  `sharenfs=rw,no_root_squash`. `zfs recv` without `-u` mounts it as root on
  the target. Mounting attacker content over `/etc/cron.d` or root's home
  gives root on the target, and the target holds root keys to **every other
  source**. One compromised source becomes all of them.
- **Status:** **Inferred** from zfs-receive(8) semantics (also KNOWLEDGE
  "Developed expertise"); not demonstrated. Prove it in the M4 ZFS VM with a
  hand-made filesystem stream, not against anything real.
- **Fix (this cycle, Linny):** receive with `-u` and override the dangerous
  properties, for example `zfs recv -u -e -x mountpoint -x canmount -x sharenfs
  -x sharesmb -o readonly=on ...`; create the parent at line 53 with
  `-o canmount=off -o mountpoint=none`. Check that the installed OpenZFS
  accepts `-x`/`-o` on **incremental** receives (I believe OpenZFS 0.8+ does;
  unverified). Optionally refuse a stream whose resulting dataset `type` isn't
  `volume`.
- **Compatible:** yes. Zvol data and existing incremental chains are
  unaffected; only property handling and mounting change. A filesystem dataset
  someone deliberately received and relied on being mounted would no longer
  auto-mount: mention it in the CHANGELOG.
- **Test:** a stubbed `zfs` that records its arguments; assert `recv` gets
  `-u` and the `-x` options. Fails on the current code.

### ZZ-2 High (design change for the human): unrestricted root-to-root SSH

- **Where:** README "SSH Setup"; `SUSER="root"` in the example config; every
  `ssh ${SUSER}@${SHOSTFQDN} ...` call.
- **Weakness:** CWE-250 (unnecessary privilege), CWE-269.
- **Attack:** root on the target (or a copy of its private key, from a backup
  of the target, say) is an interactive root shell on every source: read or
  destroy all source data, plant persistence. The key also allows port
  forwarding, so the target can reach services bound to localhost on each source.
- **Fix, compatible part (this cycle, Linny + Commela for the README):**
  document `authorized_keys` options on each source even while it stays root:
  `restrict,from="<target address>"`. Fix the muddled README steps (keys are
  generated on the **target**, `ssh-keygen` with a hyphen, and
  `ssh-copy-id root@source`). Doc-only; existing installs keep working.
- **Design change (propose to the human; don't require):** a dedicated
  unprivileged user on each source with `zfs allow` delegation limited to the
  configured dataset (`snapshot,send,hold,destroy,mount`; plus
  `create,volsize,compression,dedup,volblocksize` only if zvol creation is
  kept), and an `authorized_keys` entry with `restrict,from=...,command=` that
  runs a small guard script. The guard checks `SSH_ORIGINAL_COMMAND` against
  an allow-list (`zfs list|snapshot|send` on that dataset, `zfs destroy` of
  `<dataset>@<snapshot>` only; never the dataset itself, because delegated
  `destroy` also allows destroying the dataset). Backwards compatible if
  `SUSER=root` keeps working and the new mode is opt-in, but it needs a
  source-side component (guard script, perhaps a subpackage) and a migration
  note. Residual risk even then: a compromised target can still read every
  source's data and delete source snapshots; that's inherent to the job.

### ZZ-3 Medium: target pruning destroys snapshots of the wrong local dataset

- **Where:** line 295: `zfs list -t snapshot ... ${SZPOOL}/${SZVOL} | head -n -${DHISTORY}`
  then `zfs destroy` (line 298) on the **target**; the count comes from
  `DZPOOL/DZFOLDER` (line 185).
- **Weakness:** CWE-668 / data integrity: acts on an unintended resource.
- **Failure:** if the target has a local dataset with the source's pool and
  zvol name (common: both hosts use a pool named `tank`), the target destroys
  that unrelated dataset's older snapshots. The string comparison at line 292
  hides this most of the time, so it would surface only once someone fixes
  the comparison, which is exactly what this cycle does.
- **Fix (this cycle, Linny):** list and destroy only
  `${DZPOOL}/${DZFOLDER}/${SZVOL}@*`, and check each name starts with that
  exact prefix before `zfs destroy`. Fix the comparison (`(( ))`) in the same
  change, never before it. Also line 271 (`${USER}` instead of `${SUSER}`).
- **Compatible:** yes.
- **Test:** stubbed `zfs` with a same-named local dataset; assert no destroy
  outside the received dataset.

### ZZ-4 Medium: failures are hidden, so broken backups look healthy

- **Where:** line 375 (`> /dev/null 2&>1`: **Verified** it writes all output
  to a file `1` in the working directory and passes `2` as an argument);
  `ozo-program-loop` has no `return ${RETURN}` (ends line 365); line 379
  `MESSAGES`; several `MESSAGE=` without `ozo-log` (see KNOWLEDGE).
- **Weakness:** CWE-778 (insufficient logging), CWE-390.
- **Failure:** backups can fail for weeks with exit 0 and no journal error,
  so nobody restores-tests or notices before the data is needed. Root also
  writes a file named `1` into whatever directory it runs from (cron: root's
  home). Run by hand from a shared directory such as `/tmp`, a symlink planted
  there would be followed, though `fs.protected_symlinks`, on by default on
  EL (from memory), blocks that.
- **Fix (this cycle, Linny):** `return ${RETURN}`; send command output to the
  journal (`2>&1 | logger ...` or `systemd-cat`) instead of `/dev/null`; fix
  the redirect. **Compatible:** yes (exit code becomes truthful, which is the
  documented intent).

### ZZ-5 Low: job configs are sourced as root without checks

- **Where:** lines 315–318; the spec creates `/etc/ozo-znap-and-zhip.conf.d`
  but doesn't own it (spec `%files`).
- **Weakness:** CWE-94 / CWE-732 if the files or directory ever become
  writable by anyone but root.
- **Today:** `/etc` and an rpm-created directory are root-owned 0755, so the
  risk is only misconfiguration (a config copied in with a lax mode or owner).
- **Fix (this cycle, Linny):** before `source`, refuse a file not owned by
  root or writable by group or others, and log why; own the directory in the
  spec as `%dir %attr(0750,root,root)`. `unset` the job variables before each
  file (stops values leaking between jobs). Iterate with a glob, not `ls`.
  **Compatible:** yes for correctly installed configs; a lax-mode config would
  now be refused with a clear log line. Flag that behaviour change in the
  CHANGELOG.
- **Design (optional, for the human):** parse `KEY=value` lines instead of
  `source`. Compatible as long as the parser accepts the syntax the example uses.

### ZZ-6 Low: config values reach the source's root shell unvalidated

- **Where:** every `ssh ... zfs ... ${SZPOOL}/${SZVOL}` (lines 103, 109, 132,
  159, 230, 268, 271); `SHOSTFQDN` also becomes a local dataset name (line 319)
  and an `ssh` argument.
- **Weakness:** CWE-78 / CWE-88. `ssh` joins its arguments into a string that
  the remote shell parses, so a value with `;`, spaces or `$( )` runs on the
  source as root; a `SHOSTFQDN` starting with `-` becomes an `ssh` option.
- **Today:** the configs are root-owned, so this is same-trust; it matters
  as defence in depth and once ZZ-2's guard exists (it would reject such input).
- **Fix (this cycle, Linny):** validate against strict patterns (ZFS names
  `^[A-Za-z0-9_.:-]+(/[A-Za-z0-9_.:-]+)*$`, hostname, numeric port, size,
  `on|off`), quote expansions, put `--` before the host. **Compatible:** yes
  for valid configs.

### ZZ-7 Low: no lock, no host-key policy, no space limit

- No `flock`: overlapping cron runs can destroy a snapshot another run is
  using as its incremental base. Fix: `flock -n` on a lock file. Compatible.
- Host keys are trust-on-first-use through the README's `ssh-copy-id`. Fix:
  document checking the fingerprint; optionally use a dedicated
  `UserKnownHostsFile` with `StrictHostKeyChecking=yes`. Compatible (doc).
- A compromised source can fill the target pool with a huge stream and stop
  every other host's backups. Fix: suggest a `quota` on each
  `DZPOOL/DZFOLDER`. Doc or opt-in config; compatible.

### ZZ-8 Informational: receive parses untrusted input in the kernel

`zfs recv` processes the stream in kernel code. A malicious source can feed
it arbitrary bytes. Keep OpenZFS patched on the target. From memory; I haven't
looked up specific OpenZFS advisories and cite none.

## Shared with the other three repos

### C-1 Medium: predictable build directory lets a local user trojan a signed RPM

- **Where:** `ozo-rpmbuild.sh:8` (`TMPDIR="/var/tmp/$NAME-$VERSION"`), `:18`
  (`mkdir -p`), `:21-23` (`cp`), `:33` (`tar`), `:59` (`rpm --addsign`).
- **Weakness:** CWE-377 / CWE-379 (insecure temporary directory), supply chain.
- **Attack:** a local user on the build host pre-creates
  `/var/tmp/ozo-znap-and-zhip-1.0.0/` (world-writable `/var/tmp`, predictable
  name). `mkdir -p` succeeds silently; the attacker swaps the script between
  `cp` and `tar` (inotify makes the race easy). The trojaned script is built,
  **signed with the One Zero One key**, published, and run as root by cron on
  every installing host.
- **Precondition:** a non-human local account on the build host. One is
  planned (an agent account for Linny), so this stops being theoretical.
- **Fix (this cycle, Linny):** `mktemp -d`; `set -euo pipefail`; `cd` with
  `|| exit`; build the tarball from `git archive` of a clean tree. Build-only,
  so fully compatible.

### C-2 Medium (process): no `SECURITY.md`, private reporting off

Public repo, packages published in a public RPM repository, so people outside
the lab may run this as root. Global rules require a `SECURITY.md` (GitHub
private reporting plus `alievertz@onezeroone.dev`, OZO Lab as the model) and
the human turning private reporting on. **Verified** off. Commela writes it;
the human flips the setting. After this cycle's fixes ship, consider a
CHANGELOG line that names them as security fixes so existing installers
upgrade (Lawra on wording and any disclosure duty).

### C-3 Low: spec hygiene

- `/etc/ozo-znap-and-zhip.conf.d` is unowned (see ZZ-5).
- Script `0700`, cron file `0644 %config(noreplace)`: good.
- `License: GPL` is ambiguous; for Lawra.

### No test suite (critical under the global testing standard)

Each fix above needs a Bats test with stubbed `ssh`, `zfs` and `logger` that
fails on the current code and passes on the fix.

## Fix in this cycle vs. design change

| ID | Severity | This cycle (compatible) | Design change for the human |
|----|----------|-------------------------|-----------------------------|
| ZZ-1 | High | `recv -u` + `-x`/`-o` overrides; safe parent props | — |
| ZZ-2 | High | README: `restrict,from=`; fix SSH steps | Delegated user + `zfs allow` + forced-command guard |
| ZZ-3 | Medium | Prune only the received dataset; fix compare and `${USER}` | — |
| ZZ-4 | Medium | Truthful exit code; output to journal | — |
| ZZ-5 | Low | Owner/mode check before `source`; own conf dir | `KEY=value` parser instead of `source` |
| ZZ-6 | Low | Validate and quote config values | — |
| ZZ-7 | Low | `flock`; doc host keys and quota | — |
| C-1 | Medium | `mktemp -d` in `ozo-rpmbuild.sh` | — |
| C-2 | Medium | `SECURITY.md` (Commela); human enables reporting | — |
