# Shared set-up for the integration tests: real ZFS, real SSH, the real
# script. They run only when OZO_ZZ_INTEGRATION=1, as root, on a disposable
# target machine that can reach a disposable source machine as root over SSH
# with keys (the OZO Linux Lab: target ozo-lab-alma10, source
# ozo-lab-debian13). Each test creates its own file-backed pools named
# ozotest-zz-i* and destroys them afterwards. Never point this at real pools.
#
# Settings (environment):
#   OZO_ZZ_INTEGRATION=1        required, or every test is skipped; once it is
#                               set, a missing precondition (not root, a pool
#                               name already taken) fails the test instead
#   OZO_ZZ_SOURCE_HOST          source host name (default ozo-lab-debian13)
#   OZO_ZZ_POOL_DIR             where the pool image files go (default /var/tmp)
#
# SCRIPT, SRCHOST, SRCPOOL, TGTPOOL and CONFDIR are used by the .bats files.
# shellcheck disable=SC2034

bats_load_library bats-support
bats_load_library bats-assert

SCRIPT="${BATS_TEST_DIRNAME}/../../ozo-znap-and-zhip.sh"
SRCHOST="${OZO_ZZ_SOURCE_HOST:-ozo-lab-debian13}"
POOLDIR="${OZO_ZZ_POOL_DIR:-/var/tmp}"
SRCPOOL="ozotest-zz-isrc"
TGTPOOL="ozotest-zz-itgt"

on_source() { ssh -o BatchMode=yes "root@${SRCHOST}" "$@"; }

# A .bats file that needs more set-up defines its own setup() and teardown()
# that call integration_setup first and integration_teardown last
setup() { integration_setup; }
teardown() { integration_teardown; }

integration_setup() {
    if [[ "${OZO_ZZ_INTEGRATION:-}" != "1" ]]; then
        skip "integration tests run only with OZO_ZZ_INTEGRATION=1"
    fi
    # Opted in: a missing precondition fails, so a run that tested nothing never passes
    if [[ "$(id -u)" != "0" ]]; then
        fail "OZO_ZZ_INTEGRATION=1 is set, but the integration tests must run as root"
    fi
    # Refuse to touch pools that already exist: they may not be ours
    if zpool list -H "${TGTPOOL}" > /dev/null 2>&1 || on_source zpool list -H "${SRCPOOL}" > /dev/null 2>&1; then
        echo "A pool named ${TGTPOOL} or ${SRCPOOL} already exists; clean up by hand first." >&2
        return 1
    fi
    truncate -s 512M "${POOLDIR}/${TGTPOOL}.img"
    zpool create -o cachefile=none "${TGTPOOL}" "${POOLDIR}/${TGTPOOL}.img"
    on_source "truncate -s 512M '${POOLDIR}/${SRCPOOL}.img' && zpool create -o cachefile=none '${SRCPOOL}' '${POOLDIR}/${SRCPOOL}.img'"
    CONFDIR="${BATS_TEST_TMPDIR}/conf.d"
    mkdir -m 0755 "${CONFDIR}"
    export OZO_ZNAP_AND_ZHIP_CONFDIR="${CONFDIR}"
    export OZO_ZNAP_AND_ZHIP_LOCKFILE="${BATS_TEST_TMPDIR}/lock"
}

integration_teardown() {
    if [[ "${OZO_ZZ_INTEGRATION:-}" != "1" || "$(id -u)" != "0" ]]; then
        return 0
    fi
    zpool destroy -f "${TGTPOOL}" 2> /dev/null || true
    rm -f "${POOLDIR}/${TGTPOOL}.img"
    on_source "zpool destroy -f '${SRCPOOL}' 2> /dev/null; rm -f '${POOLDIR}/${SRCPOOL}.img'; rmdir /var/tmp/ozotest-zz-evil 2> /dev/null; true"
}

# write_config [VAR=value ...]: one job pulling SRCPOOL/vol from SRCHOST into TGTPOOL
write_config() {
    local FILE="${CONFDIR}/integration.conf" PAIR
    cat > "${FILE}" <<CONF
SSHPORT=22
SUSER="root"
SHOSTFQDN="${SRCHOST}"
SZPOOL="${SRCPOOL}"
SZVOL="vol"
SCOMPRESSION="on"
SDEDUP="off"
SVOLBLOCKSIZE="64k"
SSIZE="64M"
SHISTORY=2
DZPOOL="${TGTPOOL}"
DHISTORY=3
CONF
    for PAIR in "$@"; do
        printf '%s="%s"\n' "${PAIR%%=*}" "${PAIR#*=}" >> "${FILE}"
    done
    chmod 0644 "${FILE}"
}

# Snapshot names made by the script, oldest first
managed_snapshots() {
    zfs list -H -t snapshot -o name -s createtxg -d 1 "${1}" | grep -E '@(origin|.*-[0-9]{8}-[0-9]{6})$'
}
source_managed_snapshots() {
    on_source zfs list -H -t snapshot -o name -s createtxg -d 1 "${1}" | grep -E '@(origin|.*-[0-9]{8}-[0-9]{6})$'
}

# Write N MiB of fresh random data at a given MiB offset of the source zvol
# and print the checksum of the whole zvol afterwards
write_source_data() {
    on_source "udevadm settle; dd if=/dev/urandom of=/dev/zvol/${SRCPOOL}/vol bs=1M count=${2} seek=${1} conv=notrunc,fsync status=none && sha256sum /dev/zvol/${SRCPOOL}/vol" | cut -d ' ' -f 1
}
