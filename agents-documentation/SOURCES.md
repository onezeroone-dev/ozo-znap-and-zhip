# Sources

| Source | Accessed | What it established | Status |
|---|---|---|---|
| [../README.md](../README.md) | 2026-12-04 | Purpose, install from the One Zero One repository on EL9/EL10, configuration variables, cron and SSH setup. No restore procedure. | Current |
| [../ozo-znap-and-zhip.sh](../ozo-znap-and-zhip.sh) | 2026-12-04 | Version 1.0.0 behaviour: validation, zvol creation, `@origin` snapshot, incremental send/receive, source and target pruning, logging. Source of the bugs in KNOWLEDGE.md. | Current |
| [../ozo-znap-and-zhip.spec](../ozo-znap-and-zhip.spec) | 2026-12-04 | Installed files and modes, `Requires: bash` only, `License: GPL`. | Current |
| [../ozo-znap-and-zhip](../ozo-znap-and-zhip) | 2026-12-04 | Cron runs the script as root daily at 05:00. | Current |
| [../ozo-znap-and-zhip-host.conf.example](../ozo-znap-and-zhip-host.conf.example) | 2026-12-04 | Per-source job variables and defaults. | Current |
| [../ozo-rpmbuild.sh](../ozo-rpmbuild.sh) | 2026-12-04 | Build flow on a host with `/srv/rpmbuild`: tarball, `rpmlint`, `rpmbuild -bs/-bb`, `rpm --addsign`. | Current |
| [../CHANGELOG.md](../CHANGELOG.md), [../LICENSE](../LICENSE) | 2026-12-04 | Single 1.0.0 release (2023-03-06); licence is GPL version 2. | Current |
| `~/Git/Orchestrator/ozo-rpmbuild/SPECS/ozo-znap-and-zhip.spec` and `SRPMS/` | 2026-12-04 | The spec there is identical to this repo's; an el10 SRPM for 1.0.0 exists. | Current |
| [zfs-receive(8), OpenZFS](https://openzfs.github.io/openzfs-docs/man/master/8/zfs-receive.8.html) | man page not read | Behaviour verified in the lab instead (2026-12-06, ZFS 2.2.12 and 2.3.9): `-e` appends the last element of the sent name; `-u`, `-x` and `-o` work on full and incremental receives; `-x` of a filesystem-only property on a zvol stream only warns. | Verified by experiment |
| [zfs-list(8), OpenZFS](https://openzfs.github.io/openzfs-docs/man/master/8/zfs-list.8.html) | man page not read | Verified in the lab (ZFS 2.3.9): default order is creation order; `-t snapshot <dataset>` lists only that dataset's snapshots; `-s createtxg -d 1` works; a missing dataset exits 1. | Verified by experiment |
| [zfs-allow(8), OpenZFS](https://openzfs.github.io/openzfs-docs/man/master/8/zfs-allow.8.html) | not yet read | For a non-root source user via delegated permissions. | To consult |
| [REVIEW-2026-12-06-CODE.md](REVIEW-2026-12-06-CODE.md) | 2026-12-06 | M2 code review: findings, fixes and evidence for 1.0.1 (renumbered 2.0.0, D7). | Current |
| [REVIEW-2026-12-06-SECURITY.md](REVIEW-2026-12-06-SECURITY.md) | 2026-12-06 | PaulBlart's threat model and ZZ-1 to ZZ-8, C-1 to C-3. | Current |
