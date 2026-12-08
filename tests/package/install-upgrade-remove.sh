#!/bin/bash
# Package test for ozo-znap-and-zhip: build the RPM from this tree and the
# 1.0.0 RPM from an extracted v1.0.0 tree, install 1.0.0, change its files the
# way an operator would, upgrade, check that nothing the operator changed was
# lost and that modes, ownership and %config are right, run the script once,
# remove the package, then install fresh, verify and remove cleanly.
#
# The new package is built in a tree with a group-writable default ACL as a
# regression test: the ACL overrides rpmbuild's umask 022, so 0775 doc and
# licence directories like those in 2.0.0 fail rpmlint and the mode checks.
#
# The package requires zfs, so this runs as root on a disposable EL machine
# with ZFS and setfacl (from the acl package) installed, such as the OZO Linux
# Lab AlmaLinux VM, not in a container. It installs and removes a real package
# there: never run it on a real machine. It refuses to start if
# ozo-znap-and-zhip is installed or any of its files are already present.
#
# Usage, from the root of this tree on the test machine:
#   OZO_ZZ_PACKAGE_TEST=1 bash tests/package/install-upgrade-remove.sh <v1.0.0 tree>
# Make the v1.0.0 tree from a git checkout on the workstation, for example:
#   git -c core.autocrlf=false archive --prefix=ozotest-zz-v1.0.0/ v1.0.0 \
#       | ssh ozo-lab-alma10 'tar -C /var/tmp -xf -'
# (core.autocrlf=false matters on Windows: otherwise git archive writes CRLF
# files, which rpmbuild and bash reject.)
# Scratch files go in /var/tmp/ozotest-zz-pkg (OZO_ZZ_PACKAGE_WORKDIR) and are
# removed afterwards, as is everything the package left behind.
# Exit status: 0 when every check passes, 1 otherwise.

set -uo pipefail

NAME="ozo-znap-and-zhip"
CONFDIR="/etc/${NAME}.conf.d"
CRONFILE="/etc/cron.d/${NAME}"
SCRIPTFILE="/usr/sbin/${NAME}.sh"
DOCDIR="/usr/share/doc/${NAME}"
LICENSEDIR="/usr/share/licenses/${NAME}"
EXAMPLE="${CONFDIR}/${NAME}-host.conf.example"
LOCKFILE="/run/${NAME}.lock"
WORKDIR="${OZO_ZZ_PACKAGE_WORKDIR:-/var/tmp/ozotest-zz-pkg}"
HERE="$(cd "$(dirname -- "${0}")/../.." && pwd)"
FAIL=0

check() {
    # check DESCRIPTION COMMAND...: run COMMAND and report PASS or FAIL
    local DESCRIPTION="${1}"
    shift
    if "$@"; then
        echo "PASS ${DESCRIPTION}"
    else
        echo "FAIL ${DESCRIPTION}"
        FAIL=1
    fi
}
# shellcheck disable=SC2317  # called through check
mode_is() { [[ "$(stat -c '%a:%U:%G' -- "${1}")" == "${2}" ]]; }
# shellcheck disable=SC2317  # called through check
is_config_noreplace() { rpm -q --qf '[%{FILEFLAGS:fflags} %{FILENAMES}\n]' "${NAME}" | grep -qx "cn ${1}"; }
die() { echo "FAIL ${*}" >&2; exit 1; }

# shellcheck disable=SC2317  # called by the EXIT trap
cleanup() {
    rpm -q "${NAME}" > /dev/null 2>&1 && rpm -e "${NAME}" > /dev/null 2>&1
    rm -rf -- "${CONFDIR}" "${WORKDIR}"
    rm -f -- "${CRONFILE}" "${CRONFILE}.rpmsave" "${CRONFILE}.rpmnew" "${LOCKFILE}"
}

# Preconditions
[[ "${OZO_ZZ_PACKAGE_TEST:-}" == "1" ]] || die "set OZO_ZZ_PACKAGE_TEST=1 to run the package test (it installs and removes a package)"
[[ "$(id -u)" == "0" ]] || die "the package test must run as root"
OLDTREE="${1:-}"
[[ -n "${OLDTREE}" && -f "${OLDTREE}/${NAME}.spec" ]] || die "usage: ${0} <extracted v1.0.0 tree>"
grep -q $'\r' "${OLDTREE}/${NAME}.spec" && die "${OLDTREE} has CRLF line endings; export it with git -c core.autocrlf=false archive"
OLDVERSION="$(sed -n 's/^Version: *//p' "${OLDTREE}/${NAME}.spec")"
[[ "${OLDVERSION}" == "1.0.0" ]] || die "${OLDTREE} holds version ${OLDVERSION}, not 1.0.0"
rpm -q "${NAME}" > /dev/null 2>&1 && die "${NAME} is already installed; this machine isn't clean"
for LEFTOVER in "${CONFDIR}" "${CRONFILE}" "${CRONFILE}.rpmsave" "${CRONFILE}.rpmnew" "${SCRIPTFILE}" "${WORKDIR}"; do
    [[ -e "${LEFTOVER}" ]] && die "${LEFTOVER} already exists; this machine isn't clean"
done
trap cleanup EXIT
mkdir -p -- "${WORKDIR}"

# Build the new package with the real build script (unsigned, in scratch), in
# a tree with a group-writable default ACL like the build hosts' /srv/rpmbuild
mkdir -p -- "${WORKDIR}/newtop"
setfacl -d -m u::rwx,g::rwx,o::rx -- "${WORKDIR}/newtop" || die "setfacl on the new package's build tree (is the acl package installed?)"
if OZO_RPMBUILD_TOPDIR="${WORKDIR}/newtop" OZO_RPMBUILD_NOSIGN=1 bash "${HERE}/ozo-rpmbuild.sh" > "${WORKDIR}/build.log" 2>&1; then
    echo "PASS ozo-rpmbuild.sh builds the new package"
else
    cat "${WORKDIR}/build.log"
    die "ozo-rpmbuild.sh builds the new package"
fi
NEWRPM="$(find "${WORKDIR}/newtop/RPMS/noarch" -name "${NAME}-*.noarch.rpm" | head -n 1)"
NEWVERSION="$(rpm -qp --qf '%{VERSION}' "${NEWRPM}")"
echo "New package: ${NEWRPM}"

# Build 1.0.0 with its own spec (its build script has fixed paths and signs)
mkdir -p -- "${WORKDIR}/oldtop/SOURCES" "${WORKDIR}/oldsrc/${NAME}-1.0.0"
cp -- "${OLDTREE}/${NAME}" "${OLDTREE}/${NAME}-host.conf.example" "${OLDTREE}/${NAME}.sh" "${WORKDIR}/oldsrc/${NAME}-1.0.0/"
tar -czf "${WORKDIR}/oldtop/SOURCES/${NAME}-1.0.0.tar.gz" -C "${WORKDIR}/oldsrc" "${NAME}-1.0.0"
rpmbuild -bb --define "_topdir ${WORKDIR}/oldtop" "${OLDTREE}/${NAME}.spec" > "${WORKDIR}/oldbuild.log" 2>&1 \
    || { cat "${WORKDIR}/oldbuild.log"; die "building 1.0.0"; }
OLDRPM="$(find "${WORKDIR}/oldtop/RPMS/noarch" -name "${NAME}-1.0.0-*.noarch.rpm" | head -n 1)"
echo "Old package: ${OLDRPM}"

# rpmlint on the new binary package: no errors except the expected ones. The
# root-only modes (script 0700, configuration directory 0750) are deliberate,
# and "zfs" isn't in rpmlint's dictionary (it reports that only when a
# hunspell dictionary is installed). Warnings are printed but not judged.
LINT="$(rpmlint "${NEWRPM}" 2>&1)"
while IFS= read -r LINE; do echo "rpmlint: ${LINE}"; done <<< "${LINT}"
UNEXPECTED="$(grep ': E: ' <<< "${LINT}" | grep -vE ": E: (non-standard-executable-perm ${SCRIPTFILE} 700|non-readable ${SCRIPTFILE} 700|non-standard-dir-perm ${CONFDIR} 750|spelling-error \('zfs', '(Summary\(en_US\)|%description -l en_US) zfs -> [^']*'\))$")"
check "rpmlint reports no unexpected errors" test -z "${UNEXPECTED}"
[[ -z "${UNEXPECTED}" ]] || echo "${UNEXPECTED}"

# --- Install 1.0.0 and change it as an operator would ---
check "1.0.0 installs" rpm -i "${OLDRPM}"
sed -i 's/^00 05/30 02/' "${CRONFILE}"
printf 'SHOSTFQDN="host.example.com"\n' > "${CONFDIR}/host.conf"
chmod 0644 "${CONFDIR}/host.conf"

# --- Upgrade ---
check "upgrade to ${NEWVERSION} installs (its dependencies are met)" rpm -U "${NEWRPM}"
check "the package is now ${NEWVERSION}" test "$(rpm -q --qf '%{VERSION}' "${NAME}")" = "${NEWVERSION}"
check "the operator's cron schedule is kept (noreplace)" grep -q '^30 02 ' "${CRONFILE}"
check "no .rpmnew cron file (the shipped one didn't change)" test ! -e "${CRONFILE}.rpmnew"
check "the operator's job file is kept" grep -q 'host.example.com' "${CONFDIR}/host.conf"
check "the new script is installed" grep -q "^# Version    : ${NEWVERSION}$" "${SCRIPTFILE}"
check "script is 0700 root:root" mode_is "${SCRIPTFILE}" 700:root:root
check "conf.d is 0750 root:root after the upgrade" mode_is "${CONFDIR}" 750:root:root
check "cron file is 0644 root:root" mode_is "${CRONFILE}" 644:root:root
check "example is 0644 root:root" mode_is "${EXAMPLE}" 644:root:root
check "documentation directory is 0755 root:root" mode_is "${DOCDIR}" 755:root:root
check "licence directory is 0755 root:root" mode_is "${LICENSEDIR}" 755:root:root
check "conf.d is owned by the package" test "$(rpm -qf "${CONFDIR}")" = "$(rpm -q "${NAME}")"
check "cron file is %config(noreplace)" is_config_noreplace "${CRONFILE}"
check "example is %config(noreplace)" is_config_noreplace "${EXAMPLE}"
check "licence installed as %license" sh -c "rpm -qL ${NAME} | grep -q '/LICENSE$'"
check "dependency on zfs declared" sh -c "rpm -qR ${NAME} | grep -qx 'zfs'"
VERIFY="$(rpm -V "${NAME}" | grep -v " c ${CRONFILE}$")"
check "rpm -V shows only the operator's cron change" test -z "${VERIFY}"
[[ -z "${VERIFY}" ]] || echo "${VERIFY}"

# --- The installed script runs and fails cleanly on a job it can't reach ---
# The .invalid domain never resolves, so the job stops at the SSH check
printf 'SSHPORT=22\nSUSER="root"\nSHOSTFQDN="ozotest-zz-nohost.invalid"\nSZPOOL="ozotest-zz-nopool"\nSZVOL="vol"\nSCOMPRESSION="on"\nSDEDUP="off"\nSVOLBLOCKSIZE="64k"\nSSIZE="64M"\nSHISTORY=2\nDZPOOL="ozotest-zz-nopool"\nDHISTORY=2\n' > "${CONFDIR}/host.conf"
START="$(date +%s)"
"${SCRIPTFILE}" < /dev/null
RC=$?
check "the installed script exits 1 when the source can't be reached" test "${RC}" -eq 1
check "and logs why" sh -c "journalctl --since @${START} --no-pager -o cat | grep -qF 'Unable to SSH to ozotest-zz-nohost.invalid with keys.'"

# --- Remove ---
check "package removes" rpm -e "${NAME}"
check "script removed" test ! -e "${SCRIPTFILE}"
check "the operator's changed cron file saved as .rpmsave" grep -q '^30 02 ' "${CRONFILE}.rpmsave"
check "unchanged example removed" test ! -e "${EXAMPLE}"
check "the operator's job file left in place" test -f "${CONFDIR}/host.conf"
rm -rf -- "${CONFDIR}"
rm -f -- "${CRONFILE}.rpmsave" "${LOCKFILE}"

# --- Fresh install, verify, clean removal ---
check "fresh install" rpm -i "${NEWRPM}"
check "fresh conf.d is 0750 root:root" mode_is "${CONFDIR}" 750:root:root
check "fresh documentation directory is 0755 root:root" mode_is "${DOCDIR}" 755:root:root
check "fresh licence directory is 0755 root:root" mode_is "${LICENSEDIR}" 755:root:root
check "fresh rpm -V is clean" rpm -V "${NAME}"
check "the cron schedule is the shipped 05:00" grep -q '^00 05 ' "${CRONFILE}"
check "clean removal" rpm -e "${NAME}"
check "removal leaves no conf.d" test ! -e "${CONFDIR}"
check "removal leaves no cron file or .rpmsave" sh -c "! ls ${CRONFILE}* > /dev/null 2>&1"

if [[ "${FAIL}" -eq 0 ]]; then
    echo "All package checks passed."
else
    echo "Some package checks failed."
fi
exit "${FAIL}"
