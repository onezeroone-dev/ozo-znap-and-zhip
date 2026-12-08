#!/usr/bin/env bats
# shellcheck as a test step. Run: bats tests/unit

bats_load_library bats-support
bats_load_library bats-assert

ROOT="${BATS_TEST_DIRNAME}/../.."

@test "shellcheck passes on ozo-znap-and-zhip.sh (1.0.0 bug)" {
    run shellcheck -s bash "${OZO_SCRIPT_UNDER_TEST:-${ROOT}/ozo-znap-and-zhip.sh}"
    assert_success
}

@test "shellcheck passes on ozo-rpmbuild.sh (1.0.0 bug)" {
    run shellcheck -s bash "${OZO_RPMBUILD_UNDER_TEST:-${ROOT}/ozo-rpmbuild.sh}"
    assert_success
}

@test "shellcheck passes on the test stubs, helpers and package test" {
    run shellcheck -s bash "${ROOT}"/tests/unit/stubs/* "${ROOT}"/tests/unit/build-stubs/* "${ROOT}"/tests/unit/test_helper.bash "${ROOT}"/tests/integration/*.bash "${ROOT}"/tests/package/*.sh
    assert_success
    run shellcheck -s sh "${ROOT}"/tests/extract-guard.sh
    assert_success
}
