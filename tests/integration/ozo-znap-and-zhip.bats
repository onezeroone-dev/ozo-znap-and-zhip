#!/usr/bin/env bats
# Integration tests for ozo-znap-and-zhip.sh: real send and receive between
# two machines, retention at both ends, and a restore. Run only when asked:
#   OZO_ZZ_INTEGRATION=1 bats tests/integration
# See integration_helper.bash for what they need.

load integration_helper

@test "several cycles: retention at both ends, then restore and compare checksums" {
    write_config
    local -a SUMS=()
    local RUN
    # Run 1 creates the zvol, ships @origin and a first incremental
    run "${SCRIPT}"
    assert_success
    for RUN in 1 2 3 4 5; do
        # New data in a different place each cycle, so every snapshot differs
        SUMS[RUN]="$(write_source_data $(( RUN * 4 )) 4)"
        sleep 1
        run "${SCRIPT}"
        assert_success
    done
    # Retention: SHISTORY=2 on the source, DHISTORY=3 on the target
    run source_managed_snapshots "${SRCPOOL}/vol"
    assert_success
    [[ "${#lines[@]}" -eq 2 ]]
    run managed_snapshots "${TGTPOOL}/${SRCHOST}/vol"
    assert_success
    [[ "${#lines[@]}" -eq 3 ]]
    local -a KEPT=("${lines[@]}")
    # The newest source snapshot is the newest target snapshot (the next base)
    run source_managed_snapshots "${SRCPOOL}/vol"
    [[ "${lines[1]#*@}" == "${KEPT[2]#*@}" ]]
    # Hardening: received zvol read-only, parent unmountable
    run zfs get -H -o value readonly "${TGTPOOL}/${SRCHOST}/vol"
    assert_output "on"
    run zfs get -H -o value canmount,mountpoint "${TGTPOOL}/${SRCHOST}"
    assert_output "$(printf 'off\nnone')"
    # Restore: clone the newest and the oldest kept snapshots, compare with
    # the source's data at the time each was taken (runs 5 and 3)
    zfs clone "${KEPT[2]}" "${TGTPOOL}/restore-newest"
    zfs clone "${KEPT[0]}" "${TGTPOOL}/restore-oldest"
    udevadm settle
    run sha256sum "/dev/zvol/${TGTPOOL}/restore-newest"
    assert_output --partial "${SUMS[5]}"
    run sha256sum "/dev/zvol/${TGTPOOL}/restore-oldest"
    assert_output --partial "${SUMS[3]}"
    # A clone pins its snapshot: the next run can't prune it, and says so
    zfs destroy "${TGTPOOL}/restore-newest"
    sleep 1
    write_source_data 40 1 > /dev/null
    # Only this run's messages count, not an earlier run's
    local START
    START="$(date +%s)"
    run "${SCRIPT}"
    assert_failure 1
    # The tag has no spaces, so journalctl -t finds the messages
    run journalctl -t ozo-znap-and-zhip -p err --since "@${START}" --no-pager -o cat
    assert_output --partial "Unable to destroy ${KEPT[0]} on the target"
    zfs destroy "${TGTPOOL}/restore-oldest"
    sleep 1
    run "${SCRIPT}"
    assert_success
}

@test "restore by sending a received snapshot back to the source" {
    write_config
    run "${SCRIPT}"
    assert_success
    local SUM
    SUM="$(write_source_data 0 8)"
    sleep 1
    run "${SCRIPT}"
    assert_success
    run managed_snapshots "${TGTPOOL}/${SRCHOST}/vol"
    local NEWEST="${lines[${#lines[@]} - 1]}"
    zfs send "${NEWEST}" | on_source zfs recv -u "${SRCPOOL}/restored"
    run on_source "udevadm settle; sha256sum /dev/zvol/${SRCPOOL}/restored"
    assert_output --partial "${SUM}"
}

@test "a hostile source can't mount a filesystem stream on the target (ZZ-1)" {
    # The source offers a filesystem whose mountpoint points into the target's /var/tmp
    on_source "zfs create -o mountpoint=/var/tmp/ozotest-zz-evil ${SRCPOOL}/fs"
    write_config SZVOL=fs
    run "${SCRIPT}"
    assert_success
    run zfs get -H -o value mounted,readonly "${TGTPOOL}/${SRCHOST}/fs"
    assert_output "$(printf 'no\non')"
    run zfs get -H -o value,source mountpoint "${TGTPOOL}/${SRCHOST}/fs"
    assert_output --partial "inherited"
    run findmnt /var/tmp/ozotest-zz-evil
    assert_failure
}

@test "an upgrade carries on a chain received by 1.0.0's plain zfs recv -ev" {
    # What 1.0.0 left behind: a mountable parent and a full receive without hardening
    on_source "zfs create -s -V 64M -o volblocksize=64k ${SRCPOOL}/vol && zfs snapshot ${SRCPOOL}/vol@origin"
    zfs create "${TGTPOOL}/${SRCHOST}"
    on_source zfs send -p "${SRCPOOL}/vol@origin" | zfs recv -ev "${TGTPOOL}/${SRCHOST}"
    write_config
    write_source_data 0 2 > /dev/null
    run "${SCRIPT}"
    assert_success
    run managed_snapshots "${TGTPOOL}/${SRCHOST}/vol"
    [[ "${#lines[@]}" -eq 2 ]]
}

@test "a failed run is followed by a run that recovers" {
    write_config
    run "${SCRIPT}"
    assert_success
    # Make the target refuse the next receive: the snapshot the next run sends already exists there with other content
    zfs set readonly=off "${TGTPOOL}/${SRCHOST}/vol"
    udevadm settle
    dd if=/dev/urandom of="/dev/zvol/${TGTPOOL}/${SRCHOST}/vol" bs=1M count=1 conv=notrunc,fsync status=none
    zfs snapshot "${TGTPOOL}/${SRCHOST}/vol@local-change"
    sleep 1
    run "${SCRIPT}"
    assert_failure 1
    # Repair the target the documented way: roll back to the last received snapshot
    run managed_snapshots "${TGTPOOL}/${SRCHOST}/vol"
    zfs rollback -r "${lines[${#lines[@]} - 1]}"
    sleep 1
    run "${SCRIPT}"
    assert_success
}

@test "no snapshot in common: renaming the target's copy starts a new chain (README)" {
    write_config
    run "${SCRIPT}"
    assert_success
    local OLDSUM NEWSUM
    OLDSUM="$(write_source_data 0 4)"
    sleep 1
    run "${SCRIPT}"
    assert_success
    # Break the chain: the source loses every snapshot the target has
    on_source "zfs list -H -t snapshot -o name -d 1 ${SRCPOOL}/vol | xargs -r -n 1 zfs destroy"
    NEWSUM="$(write_source_data 8 4)"
    sleep 1
    local START
    START="$(date +%s)"
    run "${SCRIPT}"
    assert_failure 1
    run journalctl -t ozo-znap-and-zhip -p err --since "@${START}" --no-pager -o cat
    assert_output --partial "have no snapshot in common"
    # The README's repair: rename the target's copy, and the next run ships a new full @origin
    zfs rename "${TGTPOOL}/${SRCHOST}/vol" "${TGTPOOL}/${SRCHOST}/vol-oldchain"
    sleep 1
    run "${SCRIPT}"
    assert_success
    run managed_snapshots "${TGTPOOL}/${SRCHOST}/vol"
    assert_success
    assert_line --index 0 "${TGTPOOL}/${SRCHOST}/vol@origin"
    [[ "${#lines[@]}" -eq 2 ]]
    local NEWEST="${lines[1]}"
    # The new chain holds the source's current data
    zfs clone "${NEWEST}" "${TGTPOOL}/restore-new"
    udevadm settle
    run sha256sum "/dev/zvol/${TGTPOOL}/restore-new"
    assert_output --partial "${NEWSUM}"
    zfs destroy "${TGTPOOL}/restore-new"
    # The renamed copy keeps its history and is left alone
    run managed_snapshots "${TGTPOOL}/${SRCHOST}/vol-oldchain"
    assert_success
    [[ "${#lines[@]}" -eq 3 ]]
    zfs clone "${lines[2]}" "${TGTPOOL}/restore-old"
    udevadm settle
    run sha256sum "/dev/zvol/${TGTPOOL}/restore-old"
    assert_output --partial "${OLDSUM}"
    zfs destroy "${TGTPOOL}/restore-old"
    # And the chain carries on incrementally
    sleep 1
    run "${SCRIPT}"
    assert_success
}
