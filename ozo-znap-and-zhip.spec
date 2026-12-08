Name:      ozo-znap-and-zhip
Version:   2.0.1
Release:   1%{?dist}
Summary:   Pull ZFS snapshots from remote hosts with zfs send and receive over SSH
BuildArch: noarch

License:   GPL-2.0-only
URL:       https://github.com/onezeroone-dev/ozo-znap-and-zhip
Source0:   %{name}-%{version}.tar.gz

Requires:  bash
Requires:  coreutils
Requires:  cronie
Requires:  crontabs
Requires:  openssh-clients
Requires:  zfs
Requires:  /usr/bin/flock
Requires:  /usr/bin/logger

%description
This script automates the use of zfs send|receive to take and ship snapshots
of ZFS file systems over SSH and performs snapshot maintenance. It also
provides a means of creating ZFS filesystems on source systems and performing
an origin (initial) snapshot that serves as the basis for all future
incremental snapshots.

%prep
%setup -q

%build
# Nothing to build: the package is a shell script.

%install
install -D -m 0644 %{name} %{buildroot}%{_sysconfdir}/cron.d/%{name}
install -d -m 0750 %{buildroot}%{_sysconfdir}/%{name}.conf.d
install -m 0644 %{name}-host.conf.example %{buildroot}%{_sysconfdir}/%{name}.conf.d/%{name}-host.conf.example
install -D -m 0700 %{name}.sh %{buildroot}%{_sbindir}/%{name}.sh

%files
# Set default attributes so the doc and licence directories are 0755; a default ACL on the build tree would otherwise make them 0775
%defattr(-,root,root,0755)
%license LICENSE
%doc README.md CHANGELOG.md
%config(noreplace) %attr(0644,root,root) %{_sysconfdir}/cron.d/%{name}
%dir %attr(0750,root,root) %{_sysconfdir}/%{name}.conf.d
%config(noreplace) %attr(0644,root,root) %{_sysconfdir}/%{name}.conf.d/%{name}-host.conf.example
%attr(0700,root,root) %{_sbindir}/%{name}.sh

%changelog
* Mon Dec 07 2026 One Zero One RPM Manager <repositories@onezeroone.dev> - 2.0.1-1
- Package: set the documentation and licence directories to mode 0755, even
  when the build tree has a default ACL (rpmlint non-standard-dir-perm).

* Mon Dec 07 2026 One Zero One RPM Manager <repositories@onezeroone.dev> - 2.0.0-1
- Fix snapshot retention on the source and the target (see CHANGELOG.md:
  the first run after upgrading prunes the backlog)
- Report failures in the exit status and the system log
- Security: zfs receive no longer mounts received datasets, ignores the
  source's mountpoint, canmount and share properties, and sets readonly=on
- Security: refuse configuration files not owned by root or writable by others
- Validate configuration files, add a run lock
- System log tag is now ozo-znap-and-zhip (journalctl -t finds it)
- Declare dependencies, own the configuration directory, ship the licence

* Mon Mar 06 2023 One Zero One RPM Manager <repositories@onezeroone.dev> - 1.0.0-1
- Initial release
