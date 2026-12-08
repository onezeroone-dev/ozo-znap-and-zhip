#!/usr/bin/env bats
# Unit tests for ozo-rpmbuild.sh with rpm, rpmlint and rpmbuild stubbed.
# Run: bats tests/unit

bats_load_library bats-support
bats_load_library bats-assert

ROOT="${BATS_TEST_DIRNAME}/../.."

setup() {
    T="${BATS_TEST_TMPDIR}"
    export STUB_LOG="${T}/calls.log"
    export OZO_RPMBUILD_TOPDIR="${T}/rpmbuild"
    export TMPDIR="${T}/tmp"
    # An empty build tree: the script creates SOURCES and SPECS itself
    mkdir -p "${OZO_RPMBUILD_TOPDIR}" "${TMPDIR}"
    : > "${STUB_LOG}"
    export PATH="${BATS_TEST_DIRNAME}/build-stubs:${PATH}"
    # The version under test comes from the spec, so a version bump needs no test edits
    VERSION="$(sed -n 's/^Version:[[:space:]]*//p' "${ROOT}/ozo-znap-and-zhip.spec")"
    [[ -n "${VERSION}" ]] || { echo "No Version: line in the spec" >&2; return 1; }
    # An extracted release tarball: the repo's files, and no .git
    TREE="${T}/ozo-znap-and-zhip-${VERSION}"
    mkdir -p "${TREE}"
    cp "${ROOT}"/{ozo-rpmbuild.sh,ozo-znap-and-zhip,ozo-znap-and-zhip.sh,ozo-znap-and-zhip.spec,ozo-znap-and-zhip.rpmlintrc,ozo-znap-and-zhip-host.conf.example,LICENSE,README.md,CHANGELOG.md} "${TREE}/"
    cd "${TREE}" || return 1
}

@test "builds from an extracted release tarball with no .git, as the human does" {
    run bash ozo-rpmbuild.sh
    assert_success
    [[ ! -d "${TREE}/.git" ]]
    run tar -tzf "${OZO_RPMBUILD_TOPDIR}/SOURCES/ozo-znap-and-zhip-${VERSION}.tar.gz"
    assert_line "ozo-znap-and-zhip-${VERSION}/ozo-znap-and-zhip.sh"
    assert_line "ozo-znap-and-zhip-${VERSION}/ozo-znap-and-zhip"
    assert_line "ozo-znap-and-zhip-${VERSION}/ozo-znap-and-zhip-host.conf.example"
    assert_line "ozo-znap-and-zhip-${VERSION}/LICENSE"
    cmp "${TREE}/ozo-znap-and-zhip.spec" "${OZO_RPMBUILD_TOPDIR}/SPECS/ozo-znap-and-zhip.spec"
}

@test "can be run from another directory" {
    cd "${T}"
    run bash "${TREE}/ozo-rpmbuild.sh"
    assert_success
}

@test "signs the RPM for the build host's release: EL9" {
    FAKE_RHEL=9 run bash ozo-rpmbuild.sh
    assert_success
    grep -qF "rpm --addsign ${OZO_RPMBUILD_TOPDIR}/RPMS/noarch/ozo-znap-and-zhip-${VERSION}-1.el9.noarch.rpm" "${STUB_LOG}"
}

@test "signs the RPM for the build host's release: EL10" {
    FAKE_RHEL=10 run bash ozo-rpmbuild.sh
    assert_success
    grep -qF "rpm --addsign ${OZO_RPMBUILD_TOPDIR}/RPMS/noarch/ozo-znap-and-zhip-${VERSION}-1.el10.noarch.rpm" "${STUB_LOG}"
}

@test "builds in the rpmbuild tree it filled" {
    run bash ozo-rpmbuild.sh
    assert_success
    grep -qF "rpmbuild --define _topdir ${OZO_RPMBUILD_TOPDIR} -bb ${OZO_RPMBUILD_TOPDIR}/SPECS/ozo-znap-and-zhip.spec" "${STUB_LOG}"
}

@test "OZO_RPMBUILD_NOSIGN=1 builds but doesn't sign" {
    OZO_RPMBUILD_NOSIGN=1 run bash ozo-rpmbuild.sh
    assert_success
    assert_output --partial "OZO_RPMBUILD_NOSIGN=1: not signing"
    [[ -f "${OZO_RPMBUILD_TOPDIR}/RPMS/noarch/ozo-znap-and-zhip-${VERSION}-1.el9.noarch.rpm" ]]
    run grep -c -- '--addsign' "${STUB_LOG}"
    assert_output "0"
}

@test "any other OZO_RPMBUILD_NOSIGN value still signs" {
    OZO_RPMBUILD_NOSIGN=0 run bash ozo-rpmbuild.sh
    assert_success
    grep -qF "rpm --addsign ${OZO_RPMBUILD_TOPDIR}/RPMS/noarch/ozo-znap-and-zhip-${VERSION}-1.el9.noarch.rpm" "${STUB_LOG}"
}

@test "a spec that fails rpmlint stops the build with a non-zero exit" {
    FAKE_RPMLINT_STATUS=64 run bash ozo-rpmbuild.sh
    assert_failure
    run grep -c '^rpmbuild\|addsign' "${STUB_LOG}"
    assert_output "0"
}

@test "lints the built RPM with the rpmlintrc filters, then signs it" {
    run bash ozo-rpmbuild.sh
    assert_success
    local rpm="${OZO_RPMBUILD_TOPDIR}/RPMS/noarch/ozo-znap-and-zhip-${VERSION}-1.el9.noarch.rpm"
    run grep -v -e '^rpmlint --help' -e '^rpm -E' "${STUB_LOG}"
    assert_line --index 0 "rpmlint ${OZO_RPMBUILD_TOPDIR}/SPECS/ozo-znap-and-zhip.spec"
    assert_line --index 3 "rpmlint --file ozo-znap-and-zhip.rpmlintrc ${rpm}"
    assert_line --index 4 "rpm --addsign ${rpm}"
}

@test "rpmlint 2.x is told not to report filters it doesn't use" {
    FAKE_RPMLINT_V2=1 run bash ozo-rpmbuild.sh
    assert_success
    grep -qxF "rpmlint --file ozo-znap-and-zhip.rpmlintrc --ignore-unused-rpmlintrc ${OZO_RPMBUILD_TOPDIR}/RPMS/noarch/ozo-znap-and-zhip-${VERSION}-1.el9.noarch.rpm" "${STUB_LOG}"
}

@test "an rpmlint error on the built RPM stops the build before signing" {
    FAKE_RPMLINT_RPM_STATUS=64 run bash ozo-rpmbuild.sh
    assert_failure
    run grep -c -- '--addsign' "${STUB_LOG}"
    assert_output "0"
}

@test "a missing rpmlintrc is reported and nothing is built" {
    rm "${TREE}/ozo-znap-and-zhip.rpmlintrc"
    run bash ozo-rpmbuild.sh
    assert_failure
    assert_output --partial "Missing ozo-znap-and-zhip.rpmlintrc"
    run grep -c '^rpmbuild' "${STUB_LOG}"
    assert_output "0"
}

@test "a host that isn't Enterprise Linux is refused" {
    FAKE_RHEL="" run bash ozo-rpmbuild.sh
    assert_failure
    assert_output --partial "not an Enterprise Linux build host"
}

@test "a missing file is reported and nothing is built" {
    rm "${TREE}/LICENSE"
    run bash ozo-rpmbuild.sh
    assert_failure
    assert_output --partial "Missing LICENSE"
    run grep -c '^rpmbuild' "${STUB_LOG}"
    assert_output "0"
}

@test "uses a private temporary directory and removes it" {
    run bash ozo-rpmbuild.sh
    assert_success
    run find "${TMPDIR}" -mindepth 1
    assert_output ""
}
