# Shared set-up for the unit tests. Every external command the script uses
# that touches ZFS, SSH, the clock, the system log, the user or file owners is
# replaced by a stub in stubs/, so the tests run on any Linux machine with
# bash, bats, bats-support and bats-assert, as any user, with no ZFS and no
# network.
#
# OZO_SCRIPT_UNDER_TEST points the tests at another copy of the script (used
# to show that the tests fail on the 1.0.0 code).
#
# SCRIPT, RECEIVED and T are used by the .bats files that load this helper.
# shellcheck disable=SC2034

bats_load_library bats-support
bats_load_library bats-assert

# SCRIPT, RECEIVED and T are used by the .bats files that load this helper.
# shellcheck disable=SC2034
SCRIPT="${OZO_SCRIPT_UNDER_TEST:-${BATS_TEST_DIRNAME}/../../ozo-znap-and-zhip.sh}"

# The received dataset for the default configuration
# shellcheck disable=SC2034
RECEIVED="tgtpool/src.example.com/vol"

# A .bats file that needs more set-up defines its own setup() that calls
# unit_setup first
setup() { unit_setup; }

unit_setup() {
    T="${BATS_TEST_TMPDIR}"
    export STUB_LOG="${T}/calls.log"
    export LOGGER_LOG="${T}/logger.log"
    export ZFS_FAKE_COUNTER="${T}/zfs-counter"
    export DATE_FAKE_COUNTER="${T}/date-counter"
    export SRC="${T}/source"
    export TGT="${T}/target"
    mkdir -p "${SRC}" "${TGT}" "${T}/cwd"
    printf 'srcpool\tfilesystem\t\n' > "${SRC}/datasets"
    printf 'tgtpool\tfilesystem\t\n' > "${TGT}/datasets"
    : > "${SRC}/snapshots"
    : > "${TGT}/snapshots"
    : > "${STUB_LOG}"
    : > "${LOGGER_LOG}"
    export ZFS_FAKE_STATE="${TGT}"
    export SSH_FAKE_SOURCE_STATE="${SRC}"
    export PATH="${BATS_TEST_DIRNAME}/stubs:${PATH}"
    export OZO_ZNAP_AND_ZHIP_CONFDIR="${T}/conf.d"
    export OZO_ZNAP_AND_ZHIP_LOCKFILE="${T}/lock"
    unset FAKE_UID FAKE_FILE_OWNER FAKE_DIR_OWNER
    mkdir -m 0755 "${OZO_ZNAP_AND_ZHIP_CONFDIR}"
    # The 1.0.0 code writes a file named "1" into its working directory
    cd "${T}/cwd" || return 1
}

# write_config FILE [VAR=value ...]: writes a job configuration with the
# example's values (source src.example.com, srcpool/vol, target tgtpool),
# then applies the overrides; "VAR=" removes VAR.
write_config() {
    local FILE="${OZO_ZNAP_AND_ZHIP_CONFDIR}/${1}"
    shift
    local -A VALUES=(
        [SSHPORT]=22 [SUSER]=root [SHOSTFQDN]=src.example.com [SZPOOL]=srcpool
        [SZVOL]=vol [SCOMPRESSION]=on [SDEDUP]=off [SVOLBLOCKSIZE]=64k
        [SSIZE]=1GB [SHISTORY]=3 [DZPOOL]=tgtpool [DHISTORY]=180
    )
    local PAIR KEY
    for PAIR in "$@"; do
        VALUES["${PAIR%%=*}"]="${PAIR#*=}"
    done
    : > "${FILE}"
    for KEY in SSHPORT SUSER SHOSTFQDN SZPOOL SZVOL SCOMPRESSION SDEDUP SVOLBLOCKSIZE SSIZE SHISTORY DZPOOL DHISTORY; do
        if [[ -n "${VALUES[${KEY}]}" ]]; then
            printf '%s="%s"\n' "${KEY}" "${VALUES[${KEY}]}" >> "${FILE}"
        fi
    done
    chmod 0644 "${FILE}"
}

# seed_pair N [HOST]: a source zvol srcpool/vol and its copy on the target
# (tgtpool/HOST/vol), as a deployment that has already run N times leaves
# them: @origin plus N-1 timestamped snapshots, the same GUIDs on both sides.
seed_pair() {
    local N="${1}" HOST="${2:-src.example.com}" I NAME GUID=5000
    printf 'srcpool/vol\tvolume\t\n' >> "${SRC}/datasets"
    printf 'tgtpool/%s\tfilesystem\t\n' "${HOST}" >> "${TGT}/datasets"
    printf 'tgtpool/%s/vol\tvolume\treceived\n' "${HOST}" >> "${TGT}/datasets"
    for (( I = 1; I <= N; I++ )); do
        if (( I == 1 )); then NAME="origin"; else NAME="$(printf '%s-20261101-0000%02d' "${HOST}" "${I}")"; fi
        GUID=$(( GUID + 1 ))
        printf 'srcpool/vol@%s\t%s\t%s\n' "${NAME}" "${GUID}" "${GUID}" >> "${SRC}/snapshots"
        printf 'tgtpool/%s/vol@%s\t%s\t%s\n' "${HOST}" "${NAME}" "${GUID}" "${GUID}" >> "${TGT}/snapshots"
    done
}

# Snapshot names on each side
src_snapshots() { cut -f 1 "${SRC}/snapshots"; }
tgt_snapshots() { cut -f 1 "${TGT}/snapshots"; }
count_lines() { grep -c . "${1}" || true; }

# Fail every matching zfs call on the target or the source (fail_*_zfs: before
# it does anything; fail_source_zfs_after: after it has done its work, as a
# "zfs send" that writes its stream and then fails), or every matching ssh
# call (fail_ssh). Patterns are globs matched against the arguments.
fail_target_zfs() { printf '%s\n' "${1}" >> "${TGT}/fail"; }
fail_source_zfs() { printf '%s\n' "${1}" >> "${SRC}/fail"; }
fail_source_zfs_after() { printf '%s\n' "${1}" >> "${SRC}/failafter"; }
fail_ssh() { printf '%s\n' "${1}" >> "${SRC}/sshfail"; }
clear_failures() { rm -f "${TGT}/fail" "${SRC}/fail" "${SRC}/sshfail" "${TGT}/failafter" "${SRC}/failafter"; }

# Snapshot names on one side (SRC or TGT) in createtxg order, oldest first,
# whatever the order of the lines in the state file
snapshots_by_txg() { sort -t $'\t' -k 3,3n "${1}/snapshots" | cut -f 1; }

# reverse_snapshots DIR: rewrites DIR/snapshots newest first, so the order of
# the lines no longer matches createtxg order (as the fake's "zfs list" sees
# them before sorting)
reverse_snapshots() {
    tac "${1}/snapshots" > "${1}/s"
    mv "${1}/s" "${1}/snapshots"
}

# path_without COMMAND: prints a directory to use as the whole PATH. It holds
# the stubs and the real commands the script and the stubs need, except
# COMMAND, so the script's "command -v COMMAND" check fails even on a machine
# that has it (the lab VMs have ZFS and SSH).
path_without() {
    local DIR="${BATS_TEST_TMPDIR}/path-without-${1}" CMD REAL
    mkdir -p "${DIR}"
    for CMD in "${BATS_TEST_DIRNAME}"/stubs/*; do
        if [[ "$(basename "${CMD}")" != "${1}" ]]; then
            ln -sf "${CMD}" "${DIR}/"
        fi
    done
    for CMD in awk basename bash cat cut flock grep mkdir mv sort tail touch; do
        if [[ "${CMD}" != "${1}" ]]; then
            REAL="$(command -v "${CMD}")" || return 1
            ln -sf "${REAL}" "${DIR}/${CMD}"
        fi
    done
    printf '%s\n' "${DIR}"
}

# assert_refused VAR=value MESSAGE: a job with VAR=value is refused during
# validation: exit 1, MESSAGE logged at err, and nothing run on the source
assert_refused() {
    : > "${STUB_LOG}"
    : > "${LOGGER_LOG}"
    write_config job.conf "${1}"
    run "${SCRIPT}"
    assert_failure 1
    if ! grep -qF -- "local0.err|${2}" "${LOGGER_LOG}"; then
        echo "not logged at err: ${2}" >&2
        cat "${LOGGER_LOG}" >&2
        return 1
    fi
    refute_grep '^ssh' "${STUB_LOG}"
}

# assert_logged MESSAGE: MESSAGE was logged at err
assert_logged() {
    if ! grep -qF -- "local0.err|${1}" "${LOGGER_LOG}"; then
        echo "not logged at err: ${1}" >&2
        cat "${LOGGER_LOG}" >&2
        return 1
    fi
}

# refute_grep PATTERN FILE: fail if the extended regular expression matches.
# (A bare "! grep" doesn't fail a bats test, so never use one.)
refute_grep() {
    if grep -qE -- "${1}" "${2}"; then
        echo "unexpected match for '${1}' in ${2}:" >&2
        grep -E -- "${1}" "${2}" >&2
        return 1
    fi
}
