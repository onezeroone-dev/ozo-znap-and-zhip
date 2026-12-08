#!/usr/bin/env bats
# Unit tests for the source guard (ozo-znap-and-zhip-guard), the forced
# command that README.md tells operators to install on a source that the
# target reaches as an unprivileged user. The guard is extracted from the
# README, so these tests test the documented text. Run: bats tests/unit
#
# The guard sets PATH to the system directories; the test copy points it at
# the stubs instead (the only line changed), so zfs and logger are the fakes.

load test_helper

ROOT="${BATS_TEST_DIRNAME}/../.."
GUARD_PATH_LINE="PATH=/usr/sbin:/usr/bin:/sbin:/bin"

setup() {
    unit_setup
    GUARD="${BATS_TEST_TMPDIR}/ozo-znap-and-zhip-guard"
    sh "${ROOT}/tests/extract-guard.sh" "${ROOT}/README.md" > "${GUARD}.readme"
    # The PATH line is there exactly once, so the substitution below is the only change
    [[ "$(grep -cxF "${GUARD_PATH_LINE}" "${GUARD}.readme")" == "1" ]]
    sed "s|^${GUARD_PATH_LINE}\$|PATH=${BATS_TEST_DIRNAME}/stubs:${PATH}|" "${GUARD}.readme" > "${GUARD}"
    chmod 0755 "${GUARD}"
}

# run_guard COMMAND [ZVOL ...]: run the guard as sshd would, with COMMAND as
# the command the client asked for, against the fake source; the allowed
# zvols default to srcpool/vol
run_guard() {
    local COMMAND="${1}"
    shift
    if [[ $# -eq 0 ]]; then
        set -- srcpool/vol
    fi
    : > "${STUB_LOG}"
    : > "${LOGGER_LOG}"
    run env SSH_ORIGINAL_COMMAND="${COMMAND}" ZFS_FAKE_STATE="${SRC}" sh -c "${GUARD} $*"
}

# assert_allowed COMMAND [ZVOL ...]: the guard ran COMMAND as exactly these
# words, and refused nothing
assert_allowed() {
    run_guard "$@"
    if [[ "${output}" == *refused* ]] || grep -q . "${LOGGER_LOG}"; then
        echo "refused: ${1}" >&2
        return 1
    fi
    if [[ "${1}" == zfs\ * ]]; then
        assert_equal "$(tail -n 1 "${STUB_LOG}")" "zfs[source] ${1#zfs }"
    fi
}

# assert_refused_cmd COMMAND [ZVOL ...]: the guard refused COMMAND: exit 1,
# "refused" on standard error, a warning in the source's log, and no zfs call
assert_refused_cmd() {
    run_guard "$@"
    if [[ "${status}" -ne 1 || "${output}" != *"ozo-znap-and-zhip-guard: refused"* ]]; then
        printf 'not refused: %q (status %s)\n%s\n' "${1}" "${status}" "${output}" >&2
        return 1
    fi
    if ! grep -q '^auth.warning|refused: ' "${LOGGER_LOG}"; then
        printf 'refusal not logged: %q\n' "${1}" >&2
        return 1
    fi
    refute_grep '^zfs' "${STUB_LOG}"
}

@test "the README holds the guard, and it passes shellcheck as POSIX sh" {
    run sh -n "${GUARD}.readme"
    assert_success
    run shellcheck -s sh "${GUARD}.readme"
    assert_success
}

@test "the guard runs each command the script sends, for its zvol, as the same words" {
    assert_allowed "true"
    assert_allowed "zfs list -H -o name srcpool/vol"
    assert_allowed "zfs list -H -o name -t snapshot srcpool/vol@origin"
    assert_allowed "zfs list -H -t snapshot -o name,guid -s createtxg -d 1 srcpool/vol"
    assert_allowed "zfs snapshot srcpool/vol@origin"
    assert_allowed "zfs snapshot srcpool/vol@src.example.com-20261207-050001"
    assert_allowed "zfs send -p srcpool/vol@origin"
    assert_allowed "zfs send -p -i srcpool/vol@origin srcpool/vol@src.example.com-20261207-050001"
    assert_allowed "zfs destroy srcpool/vol@src.example.com-20261207-050001"
    assert_allowed "zfs destroy srcpool/vol@origin"
}

@test "the guard answers the script's check for zfs" {
    run_guard "command -v zfs"
    assert_success
    assert_output "${BATS_TEST_DIRNAME}/stubs/zfs"
}

@test "the guard passes on the exit status of the command it runs" {
    fail_source_zfs "snapshot *"
    run_guard "zfs snapshot srcpool/vol@origin"
    assert_failure 1
    assert_output --partial "injected failure"
    refute_output --partial "refused"
}

@test "the guard refuses a shell, a login and other programs" {
    assert_refused_cmd ""
    assert_refused_cmd "sh"
    assert_refused_cmd "bash -i"
    assert_refused_cmd "id"
    assert_refused_cmd "internal-sftp"
    assert_refused_cmd "scp -t /tmp"
    assert_refused_cmd "true id"
    assert_refused_cmd "command -v sh"
    assert_refused_cmd "/usr/sbin/zfs list -H -o name srcpool/vol"
}

@test "the guard refuses shell syntax, quoting and odd characters inside allowed commands" {
    assert_refused_cmd "true; id"
    assert_refused_cmd "true && id"
    assert_refused_cmd "true | id"
    assert_refused_cmd 'zfs list -H -o name $(id)'
    assert_refused_cmd 'zfs list -H -o name `id`'
    assert_refused_cmd "zfs list -H -o name 'srcpool/vol'"
    assert_refused_cmd 'zfs list -H -o name "srcpool/vol"'
    assert_refused_cmd "zfs list -H -o name srcpool/vol > /tmp/x"
    assert_refused_cmd $'zfs list -H -o name srcpool/vol\nid'
    assert_refused_cmd $'zfs list -H -o name\tsrcpool/vol'
    assert_refused_cmd "zfs list -H -o name srcpool/*"
    assert_refused_cmd "zfs list -H -o name srcpool/vo?"
    assert_refused_cmd "zfs destroy srcpool/vol@src.example.com-2026120[0-9]-050001"
}

@test "the guard refuses destroying the zvol itself, ranges, lists and options" {
    assert_refused_cmd "zfs destroy srcpool/vol"
    assert_refused_cmd "zfs destroy -r srcpool/vol"
    assert_refused_cmd "zfs destroy -R srcpool/vol"
    assert_refused_cmd "zfs destroy -r srcpool/vol@origin"
    assert_refused_cmd "zfs destroy srcpool/vol@origin -R"
    assert_refused_cmd "zfs destroy srcpool/vol@origin%src.example.com-20261207-050001"
    assert_refused_cmd "zfs destroy srcpool/vol@%"
    assert_refused_cmd "zfs destroy srcpool/vol@origin,src.example.com-20261207-050001"
    assert_refused_cmd "zfs destroy srcpool/vol@"
    assert_refused_cmd "zfs destroy srcpool/vol@a@b"
    assert_refused_cmd "zfs destroy srcpool/vol@origin srcpool/vol@origin"
}

@test "the guard refuses other datasets, and names that only start like the zvol" {
    assert_refused_cmd "zfs snapshot srcpool/other@origin"
    assert_refused_cmd "zfs snapshot srcpool/vol2@origin"
    assert_refused_cmd "zfs snapshot srcpool@origin"
    assert_refused_cmd "zfs destroy srcpool/other@origin"
    assert_refused_cmd "zfs destroy srcpool/vol/child@origin"
    assert_refused_cmd "zfs send -p srcpool/other@origin"
    assert_refused_cmd "zfs send -p -i srcpool/other@origin srcpool/vol@b"
    assert_refused_cmd "zfs send -p -i srcpool/vol@origin srcpool/other@b"
    assert_refused_cmd "zfs list -H -o name srcpool/other"
    assert_refused_cmd "zfs list -H -o name srcpool"
    assert_refused_cmd "zfs list -H -o name -t snapshot srcpool/other@origin"
    assert_refused_cmd "zfs list -H -o name -t snapshot srcpool/vol@other"
    assert_refused_cmd "zfs list -H -t snapshot -o name,guid -s createtxg -d 1 srcpool/other"
}

@test "the guard refuses other zfs subcommands and options" {
    assert_refused_cmd "zfs create -s -o compression=on -o dedup=off -o volblocksize=64k -V 1GB srcpool/vol"
    assert_refused_cmd "zfs create -s -V 1GB srcpool/vol"
    assert_refused_cmd "zfs recv srcpool/vol"
    assert_refused_cmd "zfs receive -F srcpool/vol"
    assert_refused_cmd "zfs rollback srcpool/vol@origin"
    assert_refused_cmd "zfs rollback -r srcpool/vol@origin"
    assert_refused_cmd "zfs set readonly=on srcpool/vol"
    assert_refused_cmd "zfs allow srcpool/vol"
    assert_refused_cmd "zfs rename srcpool/vol srcpool/vol2"
    assert_refused_cmd "zfs clone srcpool/vol@origin srcpool/clone"
    assert_refused_cmd "zfs hold keep srcpool/vol@origin"
    assert_refused_cmd "zfs send -R srcpool/vol@origin"
    assert_refused_cmd "zfs send srcpool/vol@origin"
    assert_refused_cmd "zfs send -p -I srcpool/vol@origin srcpool/vol@b"
    assert_refused_cmd "zfs send -p -i srcpool/vol@origin"
    assert_refused_cmd "zfs list"
    assert_refused_cmd "zfs list -H -o name srcpool/vol srcpool/other"
    assert_refused_cmd "zfs list -r -o name srcpool/vol"
    assert_refused_cmd "zfs list -H -t snapshot -o name,guid -s createtxg -d 9 srcpool/vol"
    assert_refused_cmd "zpool list"
}

@test "the guard shows and logs a refused command as one printable line, without escapes" {
    # A newline that would forge a second log line, a terminal title escape and a bell
    run_guard $'id\n\e]0;owned\aFAKE: guard allowed root'
    assert_failure 1
    assert_equal "${#lines[@]}" 1
    assert_output "ozo-znap-and-zhip-guard: refused: id??]0;owned?FAKE: guard allowed root"
    assert_equal "$(grep -c . "${LOGGER_LOG}")" 1
    assert_equal "$(cat "${LOGGER_LOG}")" "auth.warning|refused: id??]0;owned?FAKE: guard allowed root"
    refute_grep $'[\x01-\x1f\x7f]' "${LOGGER_LOG}"
}

@test "the guard cuts a long refused command to 200 characters in its message and log" {
    local LONG
    LONG="$(printf 'x%.0s' $(seq 1 300));"
    run_guard "${LONG}"
    assert_failure 1
    assert_output "ozo-znap-and-zhip-guard: refused: $(printf 'x%.0s' $(seq 1 200))"
    assert_equal "$(cat "${LOGGER_LOG}")" "auth.warning|refused: $(printf 'x%.0s' $(seq 1 200))"
}

@test "the guard with no zvols named refuses even the script's commands" {
    assert_refused_cmd "zfs list -H -o name srcpool/vol" ""
    assert_refused_cmd "zfs snapshot srcpool/vol@origin" ""
}

@test "the guard allows every zvol it is given, and only those" {
    assert_allowed "zfs snapshot srcpool/vol@origin" srcpool/vol srcpool/data
    assert_allowed "zfs destroy srcpool/data@origin" srcpool/vol srcpool/data
    assert_allowed "zfs send -p srcpool/data@origin" srcpool/vol srcpool/data
    assert_refused_cmd "zfs destroy srcpool/other@origin" srcpool/vol srcpool/data
    # An incremental send is between two snapshots of the same zvol
    assert_allowed "zfs send -p -i srcpool/data@origin srcpool/data@b" srcpool/vol srcpool/data
    assert_refused_cmd "zfs send -p -i srcpool/vol@origin srcpool/data@b" srcpool/vol srcpool/data
}

@test "the script runs whole cycles, with pruning, through the guard as an unprivileged user" {
    export SSH_FAKE_FORCED_COMMAND="${GUARD} srcpool/vol"
    # The operator created the zvol, as the README says
    printf 'srcpool/vol\tvolume\t\n' >> "${SRC}/datasets"
    write_config job.conf SUSER=zfsbackup SHISTORY=2 DHISTORY=3
    for RUN in 1 2 3 4 5; do
        run "${SCRIPT}"
        assert_success
    done
    refute_grep 'refused' "${LOGGER_LOG}"
    grep -qF 'ssh -p 22 -o BatchMode=yes -- zfsbackup@src.example.com zfs destroy srcpool/vol@' "${STUB_LOG}"
    # SHISTORY=2 on the source, DHISTORY=3 on the target
    run src_snapshots
    assert_equal "${#lines[@]}" 2
    run tgt_snapshots
    assert_equal "${#lines[@]}" 3
    refute_grep '^srcpool/vol@origin' "${SRC}/snapshots"
}

@test "through the guard, the script can't create a missing zvol: the run fails and says so" {
    export SSH_FAKE_FORCED_COMMAND="${GUARD} srcpool/vol"
    write_config job.conf SUSER=zfsbackup
    run "${SCRIPT}"
    assert_failure 1
    assert_logged "Unable to create srcpool/vol on src.example.com."
    grep -qF 'auth.warning|refused: zfs create -s -o compression=on -o dedup=off -o volblocksize=64k -V 1GB srcpool/vol' "${LOGGER_LOG}"
    refute_grep '^srcpool/vol' "${SRC}/datasets"
    refute_grep 'zfs\[source\] create' "${STUB_LOG}"
}
