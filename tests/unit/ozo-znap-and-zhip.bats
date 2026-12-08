#!/usr/bin/env bats
# Unit tests for ozo-znap-and-zhip.sh. Run: bats tests/unit
# Tests marked "(1.0.0 bug)" fail on the 1.0.0 code and pass on the fix.

load test_helper

# --- Backwards compatibility ------------------------------------------------

@test "first run creates a missing source zvol with the configured options" {
    write_config job.conf
    run "${SCRIPT}"
    grep -qF 'zfs create -s -o compression=on -o dedup=off -o volblocksize=64k -V 1GB srcpool/vol' "${STUB_LOG}"
    run grep -P '^srcpool/vol\tvolume\t' "${SRC}/datasets"
    assert_success
}

@test "first run ships @origin, then a snapshot named after the host in Europe/London time" {
    write_config job.conf
    run "${SCRIPT}"
    assert_success
    run tgt_snapshots
    assert_output "$(printf '%s\n' "${RECEIVED}@origin" "${RECEIVED}@src.example.com-20261206-100001")"
    grep -qF 'date TZ=Europe/London +%Y%m%d-%H%M%S' "${STUB_LOG}"
}

@test "repeated runs ship a chain of incremental snapshots" {
    write_config job.conf SHISTORY=10 DHISTORY=10
    for RUN in 1 2 3; do
        run "${SCRIPT}"
        assert_success
    done
    run count_lines "${TGT}/snapshots"
    assert_output "4"
    grep -qF 'zfs send -p -i srcpool/vol@src.example.com-20261206-100002 srcpool/vol@src.example.com-20261206-100003' "${STUB_LOG}"
}

@test "an existing 1.0.0 deployment carries on from its last snapshot" {
    seed_pair 3
    write_config job.conf SHISTORY=10 DHISTORY=10
    run "${SCRIPT}"
    assert_success
    grep -qF 'zfs send -p -i srcpool/vol@src.example.com-20261101-000003 srcpool/vol@src.example.com-20261206-100001' "${STUB_LOG}"
}

@test "every message is logged with the tag ozo-znap-and-zhip, which journalctl -t can find (1.0.0 tag had spaces)" {
    write_config job.conf
    run "${SCRIPT}"
    assert_success
    [[ -s "${LOGGER_LOG}.tags" ]]
    run sort -u "${LOGGER_LOG}.tags"
    assert_output "ozo-znap-and-zhip"
}

@test "a successful run exits 0 and logs the start and the success" {
    write_config job.conf
    run "${SCRIPT}"
    assert_success
    grep -qF 'local0.info|OZO Znap and Zhip process starting.' "${LOGGER_LOG}"
    grep -qF 'local0.info|Finished with success.' "${LOGGER_LOG}"
}

@test "no configuration files: exit 0 with a warning" {
    run "${SCRIPT}"
    assert_success
    grep -qF 'local0.warning|No configuration files found' "${LOGGER_LOG}"
}

@test "a configuration without SSHPORT uses port 22 (1.0.0 bug)" {
    write_config job.conf SSHPORT=
    run "${SCRIPT}"
    assert_success
    grep -qF 'ssh -p 22 ' "${STUB_LOG}"
}

# --- Failures are reported (ZZ-4) --------------------------------------------

@test "a failed receive exits 1 and logs at err (1.0.0 bug)" {
    write_config job.conf
    fail_target_zfs 'recv *'
    run "${SCRIPT}"
    assert_failure 1
    grep -qF 'local0.err|Error shipping snapshot' "${LOGGER_LOG}"
    grep -qF 'local0.err|Finished with errors.' "${LOGGER_LOG}"
}

@test "zfs error output reaches the system log, and no file named 1 is written (1.0.0 bug)" {
    write_config job.conf
    fail_target_zfs 'recv *'
    run "${SCRIPT}"
    grep -qF 'fake zfs: injected failure for: recv' "${LOGGER_LOG}"
    [[ ! -e "${T}/cwd/1" ]]
}

@test "an unreachable source exits 1 and logs at err (1.0.0 bug)" {
    write_config job.conf
    echo '*' > "${SRC}/sshfail"
    run "${SCRIPT}"
    assert_failure 1
    grep -qF 'local0.err|Unable to SSH to src.example.com with keys.' "${LOGGER_LOG}"
}

@test "running as a user other than root exits 1 (1.0.0 bug)" {
    write_config job.conf
    FAKE_UID=1000 run "${SCRIPT}"
    assert_failure 1
    grep -qF 'local0.err|Please run this script as root.' "${LOGGER_LOG}"
}

@test "a missing setting is logged by name and the job fails (1.0.0 bug)" {
    write_config job.conf SZPOOL=
    run "${SCRIPT}"
    assert_failure 1
    grep -qF 'local0.err|User-defined variable SZPOOL is not set.' "${LOGGER_LOG}"
}

@test "one failing job doesn't stop the next, and the run exits 1" {
    write_config a.conf SZPOOL=
    write_config b.conf
    run "${SCRIPT}"
    assert_failure 1
    run tgt_snapshots
    assert_line "${RECEIVED}@origin"
}

@test "no local zfs: exit 1 with an error, nothing run on the source" {
    write_config job.conf
    run env PATH="$(path_without zfs)" "${SCRIPT}"
    assert_failure 1
    assert_logged 'Local system is missing ZFS.'
    refute_grep '^ssh' "${STUB_LOG}"
}

@test "no local ssh: exit 1 with an error, nothing changed on the target" {
    write_config job.conf
    run env PATH="$(path_without ssh)" "${SCRIPT}"
    assert_failure 1
    assert_logged 'Local system is missing SSH.'
    refute_grep 'zfs\[target\] (create|recv|destroy)' "${STUB_LOG}"
}

@test "no zfs on the source: exit 1 with an error, nothing changed on the target" {
    write_config job.conf
    fail_ssh 'command -v zfs'
    run "${SCRIPT}"
    assert_failure 1
    assert_logged 'Remote host src.example.com is missing ZFS.'
    refute_grep 'zfs\[target\] (create|recv|destroy)' "${STUB_LOG}"
}

@test "the target's parent dataset can't be created: exit 1, nothing received" {
    write_config job.conf
    fail_target_zfs 'create -o canmount=off *'
    run "${SCRIPT}"
    assert_failure 1
    assert_logged 'Unable to create local zfolder tgtpool/src.example.com.'
    refute_grep '^ssh .* zfs (create|snapshot)' "${STUB_LOG}"
    refute_grep 'zfs\[target\] recv' "${STUB_LOG}"
}

@test "the source zvol can't be created: exit 1, nothing snapshotted or received" {
    write_config job.conf
    fail_source_zfs 'create *'
    run "${SCRIPT}"
    assert_failure 1
    assert_logged 'Unable to create srcpool/vol on src.example.com.'
    assert_logged 'Source Zvol does not exist or could not be created'
    refute_grep 'zfs\[source\] snapshot' "${STUB_LOG}"
    refute_grep 'zfs\[target\] recv' "${STUB_LOG}"
}

@test "the @origin snapshot can't be taken: exit 1, nothing received" {
    write_config job.conf
    fail_source_zfs 'snapshot *'
    run "${SCRIPT}"
    assert_failure 1
    assert_logged 'Failed to create snapshot srcpool/vol@origin on src.example.com.'
    assert_logged 'Attempt to create origin snapshot failed.'
    refute_grep 'zfs\[target\] recv' "${STUB_LOG}"
}

@test "a new snapshot can't be taken: exit 1, nothing received or pruned" {
    seed_pair 5
    write_config job.conf SHISTORY=2 DHISTORY=2
    fail_source_zfs 'snapshot *'
    run "${SCRIPT}"
    assert_failure 1
    assert_logged 'Failed to create snapshot srcpool/vol@src.example.com-20261206-100001 on src.example.com.'
    assert_logged 'Attempt to snap failed.'
    refute_grep 'zfs\[target\] recv' "${STUB_LOG}"
    refute_grep 'destroy' "${STUB_LOG}"
}

@test "a send that fails after the receive succeeded still fails the run, and nothing is pruned" {
    seed_pair 5
    write_config job.conf SHISTORY=2 DHISTORY=2
    fail_source_zfs_after 'send *'
    run "${SCRIPT}"
    assert_failure 1
    assert_logged 'Error shipping snapshot srcpool/vol@src.example.com-20261206-100001 from src.example.com to tgtpool/src.example.com (send status 1, receive status 0).'
    # The receive did happen, so only the send side's status caught it
    run tgt_snapshots
    assert_line "${RECEIVED}@src.example.com-20261206-100001"
    refute_grep 'destroy' "${STUB_LOG}"
}

@test "the target's snapshots can't be listed: exit 1, nothing snapshotted or pruned" {
    seed_pair 3
    write_config job.conf SHISTORY=1 DHISTORY=1
    fail_target_zfs 'list -H -t snapshot *'
    run "${SCRIPT}"
    assert_failure 1
    assert_logged 'Unable to list the snapshots of srcpool/vol on src.example.com or of tgtpool/src.example.com/vol.'
    refute_grep 'zfs\[source\] snapshot' "${STUB_LOG}"
    refute_grep 'destroy' "${STUB_LOG}"
}

@test "the source's snapshots can't be listed: exit 1, nothing snapshotted or pruned" {
    seed_pair 3
    write_config job.conf SHISTORY=1 DHISTORY=1
    fail_source_zfs 'list -H -t snapshot *'
    run "${SCRIPT}"
    assert_failure 1
    assert_logged 'Unable to list the snapshots of srcpool/vol on src.example.com or of tgtpool/src.example.com/vol.'
    refute_grep 'zfs\[source\] snapshot' "${STUB_LOG}"
    refute_grep 'destroy' "${STUB_LOG}"
}

@test "the lock file can't be opened: exit 1 with an error, nothing run" {
    write_config job.conf
    OZO_ZNAP_AND_ZHIP_LOCKFILE="${T}/no-such-directory/lock" run "${SCRIPT}"
    assert_failure 1
    assert_logged "Unable to open lock file ${T}/no-such-directory/lock."
    refute_grep '^ssh' "${STUB_LOG}"
}

# --- Incremental base ---------------------------------------------------------

@test "after a failed ship the next run recovers (1.0.0 bug)" {
    write_config job.conf SHISTORY=10 DHISTORY=10
    run "${SCRIPT}"
    assert_success
    fail_target_zfs 'recv *'
    run "${SCRIPT}"
    assert_failure 1
    clear_failures
    run "${SCRIPT}"
    assert_success
    run tgt_snapshots
    assert_line "${RECEIVED}@src.example.com-20261206-100003"
}

@test "a manual snapshot on the source doesn't break the next incremental (1.0.0 bug)" {
    seed_pair 3
    printf 'srcpool/vol@aaa-manual\t9001\t9001\n' >> "${SRC}/snapshots"
    write_config job.conf SHISTORY=10 DHISTORY=10
    run "${SCRIPT}"
    assert_success
    run tgt_snapshots
    assert_line "${RECEIVED}@src.example.com-20261206-100001"
}

@test "no snapshot in common: exit 1 with a clear error" {
    seed_pair 3
    # The target lost its snapshots; the dataset is still there
    grep -v '@' "${TGT}/snapshots" > "${TGT}/s" || true
    mv "${TGT}/s" "${TGT}/snapshots"
    write_config job.conf
    run "${SCRIPT}"
    assert_failure 1
    grep -qF 'have no snapshot in common' "${LOGGER_LOG}"
}

@test "a source with snapshots but no copy on the target gets a full @origin send (1.0.0 bug)" {
    printf 'srcpool/vol\tvolume\t\n' >> "${SRC}/datasets"
    printf 'srcpool/vol@someone-elses\t7001\t7001\n' >> "${SRC}/snapshots"
    write_config job.conf
    run "${SCRIPT}"
    assert_success
    run tgt_snapshots
    assert_output "$(printf '%s\n' "${RECEIVED}@origin" "${RECEIVED}@src.example.com-20261206-100001")"
}

# --- Retention (ZZ-3, D3) ------------------------------------------------------

@test "source retention compares numbers, not strings: 11 snapshots, SHISTORY=3 keeps 3 (1.0.0 bug)" {
    seed_pair 10
    write_config job.conf SHISTORY=3 DHISTORY=50
    run "${SCRIPT}"
    assert_success
    run src_snapshots
    assert_output "$(printf 'srcpool/vol@src.example.com-20261101-0000%02d\n' 9 10; echo 'srcpool/vol@src.example.com-20261206-100001')"
}

@test "source snapshots are destroyed as SUSER, not USER (1.0.0 bug)" {
    seed_pair 5
    write_config job.conf SUSER=backup SHISTORY=3 DHISTORY=50
    USER=nobody run "${SCRIPT}"
    assert_success
    grep -qF 'ssh -p 22 -o BatchMode=yes -- backup@src.example.com zfs destroy srcpool/vol@origin' "${STUB_LOG}"
    refute_grep 'nobody@' "${STUB_LOG}"
}

@test "target retention prunes the received zvol to DHISTORY (1.0.0 bug)" {
    seed_pair 10
    write_config job.conf SHISTORY=50 DHISTORY=3
    run "${SCRIPT}"
    assert_success
    run tgt_snapshots
    assert_output "$(printf '%s\n' "${RECEIVED}@src.example.com-20261101-000009" "${RECEIVED}@src.example.com-20261101-000010" "${RECEIVED}@src.example.com-20261206-100001")"
}

@test "target retention never touches a local dataset with the source's name (ZZ-3)" {
    seed_pair 6
    # The target has its own srcpool/vol, with snapshots named exactly as this
    # script names its own (@origin and @SHOSTFQDN-YYYYmmdd-HHMMSS), so only
    # pruning the right dataset keeps them safe
    printf 'srcpool\tfilesystem\t\nsrcpool/vol\tvolume\t\n' >> "${TGT}/datasets"
    printf 'srcpool/vol@origin\t8001\t8001\n' >> "${TGT}/snapshots"
    for I in 2 3 4 5 6; do printf 'srcpool/vol@src.example.com-20250101-00000%s\t%s\t%s\n' "${I}" "$((8000 + I))" "$((8000 + I))" >> "${TGT}/snapshots"; done
    write_config job.conf SHISTORY=50 DHISTORY=3
    run "${SCRIPT}"
    assert_success
    run grep -c '^srcpool/vol@' "${TGT}/snapshots"
    assert_output "6"
    refute_grep 'zfs\[target\] destroy srcpool/' "${STUB_LOG}"
    # And the received copy was pruned, so retention did run
    run grep -c "^${RECEIVED}@" "${TGT}/snapshots"
    assert_output "3"
}

@test "retention and the incremental base follow createtxg order, not the order zfs lists in" {
    seed_pair 6
    # Same snapshots, listed newest first on both sides: only "-s createtxg"
    # puts them oldest first
    reverse_snapshots "${SRC}"
    reverse_snapshots "${TGT}"
    write_config job.conf SHISTORY=2 DHISTORY=3
    run "${SCRIPT}"
    assert_success
    # The incremental base is the newest common snapshot
    grep -qF 'zfs send -p -i srcpool/vol@src.example.com-20261101-000006 srcpool/vol@src.example.com-20261206-100001' "${STUB_LOG}"
    # The oldest snapshots were pruned, and the newest kept
    run snapshots_by_txg "${SRC}"
    assert_output "$(printf '%s\n' 'srcpool/vol@src.example.com-20261101-000006' 'srcpool/vol@src.example.com-20261206-100001')"
    run snapshots_by_txg "${TGT}"
    assert_output "$(printf '%s\n' "${RECEIVED}@src.example.com-20261101-000005" "${RECEIVED}@src.example.com-20261101-000006" "${RECEIVED}@src.example.com-20261206-100001")"
}

@test "snapshots this script didn't make are never pruned" {
    seed_pair 5
    # An older manual snapshot on the source
    printf 'srcpool/vol@manual\t4000\t4000\n' | cat - "${SRC}/snapshots" > "${SRC}/s"
    mv "${SRC}/s" "${SRC}/snapshots"
    write_config job.conf SHISTORY=2 DHISTORY=50
    run "${SCRIPT}"
    assert_success
    run src_snapshots
    assert_line 'srcpool/vol@manual'
    run grep -c '@src.example.com-\|@origin' "${SRC}/snapshots"
    assert_output "2"
}

@test "a snapshot that can't be destroyed (a clone or hold) makes the run exit 1" {
    seed_pair 5
    write_config job.conf SHISTORY=50 DHISTORY=3
    fail_target_zfs 'destroy *'
    run "${SCRIPT}"
    assert_failure 1
    grep -qF "local0.err|Unable to destroy ${RECEIVED}@origin on the target" "${LOGGER_LOG}"
}

@test "SHISTORY or DHISTORY of 0 is refused, so the incremental base is never pruned" {
    local VAR VALUE
    for VAR in SHISTORY DHISTORY; do
        for VALUE in 0 00 -1 abc 3x; do
            assert_refused "${VAR}=${VALUE}" "${VAR} (${VALUE}) must be a whole number of at least 1."
        done
    done
}

@test "a history with a leading zero is read as decimal, not octal" {
    seed_pair 10
    write_config job.conf SHISTORY=09 DHISTORY=50
    run "${SCRIPT}"
    assert_success
    run count_lines "${SRC}/snapshots"
    assert_output "9"
}

# --- Receive hardening (ZZ-1) ----------------------------------------------------

@test "receive never mounts and overrides mount, share and readonly properties (ZZ-1, 1.0.0 bug)" {
    write_config job.conf
    run "${SCRIPT}"
    assert_success
    run grep -c 'zfs\[target\] recv -u -e -v -x mountpoint -x canmount -x sharenfs -x sharesmb -o readonly=on tgtpool/src.example.com$' "${STUB_LOG}"
    assert_output "2"
}

@test "a new target parent dataset is created unmountable (ZZ-1, 1.0.0 bug)" {
    write_config job.conf
    run "${SCRIPT}"
    grep -qF 'zfs[target] create -o canmount=off -o mountpoint=none tgtpool/src.example.com' "${STUB_LOG}"
}

# --- Configuration files (ZZ-5, ZZ-6) -----------------------------------------------

@test "job variables don't leak from one configuration to the next (1.0.0 bug)" {
    write_config a.conf SSHPORT=2222 SHOSTFQDN=a.example.com
    write_config b.conf SSHPORT= SHOSTFQDN=b.example.com
    run "${SCRIPT}"
    grep -qF 'ssh -p 22 -o BatchMode=yes -- root@b.example.com' "${STUB_LOG}"
    refute_grep 'ssh -p 2222 .*b\.example\.com' "${STUB_LOG}"
}

@test "a configuration writable by others is refused (ZZ-5, 1.0.0 bug)" {
    write_config job.conf
    chmod 0666 "${OZO_ZNAP_AND_ZHIP_CONFDIR}/job.conf"
    run "${SCRIPT}"
    assert_failure 1
    grep -qF 'is writable by group or others (mode 666); refusing to use it.' "${LOGGER_LOG}"
    refute_grep '^ssh' "${STUB_LOG}"
}

@test "a configuration not owned by root is refused (ZZ-5, 1.0.0 bug)" {
    write_config job.conf
    FAKE_FILE_OWNER=1000 run "${SCRIPT}"
    assert_failure 1
    assert_logged "${OZO_ZNAP_AND_ZHIP_CONFDIR}/job.conf is not owned by root; refusing to use it."
    refute_grep '^ssh' "${STUB_LOG}"
}

@test "a configuration directory not owned by root is refused, and no job runs (ZZ-5)" {
    write_config job.conf
    FAKE_DIR_OWNER=1000 run "${SCRIPT}"
    assert_failure 1
    assert_logged "${OZO_ZNAP_AND_ZHIP_CONFDIR} is not owned by root; refusing to use it."
    refute_grep 'Processing configuration' "${LOGGER_LOG}"
    refute_grep '^ssh' "${STUB_LOG}"
}

@test "a configuration directory writable by group is refused, and no job runs (ZZ-5)" {
    write_config job.conf
    chmod 0775 "${OZO_ZNAP_AND_ZHIP_CONFDIR}"
    run "${SCRIPT}"
    assert_failure 1
    assert_logged "${OZO_ZNAP_AND_ZHIP_CONFDIR} is writable by group or others (mode 775); refusing to use it."
    refute_grep '^ssh' "${STUB_LOG}"
}

@test "a *conf entry that isn't a regular file is skipped, the other jobs run, and the run exits 1" {
    mkdir "${OZO_ZNAP_AND_ZHIP_CONFDIR}/a-directory.conf"
    write_config b.conf
    run "${SCRIPT}"
    assert_failure 1
    assert_logged "${OZO_ZNAP_AND_ZHIP_CONFDIR}/a-directory.conf is not a regular file; skipping it."
    run tgt_snapshots
    assert_line "${RECEIVED}@origin"
}

@test "a configuration with a syntax error is skipped with an error, the other jobs run" {
    printf 'SZPOOL="unterminated\n' > "${OZO_ZNAP_AND_ZHIP_CONFDIR}/a.conf"
    chmod 0644 "${OZO_ZNAP_AND_ZHIP_CONFDIR}/a.conf"
    write_config b.conf
    run "${SCRIPT}"
    assert_failure 1
    assert_logged "Unable to read ${OZO_ZNAP_AND_ZHIP_CONFDIR}/a.conf; skipping it."
    run tgt_snapshots
    assert_line "${RECEIVED}@origin"
}

@test "a shell command in a ZFS name is refused before anything runs (ZZ-6, 1.0.0 bug)" {
    write_config job.conf 'SZVOL=vol;touch pwned'
    run "${SCRIPT}"
    assert_failure 1
    [[ ! -e "${T}/cwd/pwned" ]]
    grep -qF 'SZVOL (vol;touch pwned) is not a valid ZFS name.' "${LOGGER_LOG}"
    refute_grep '^ssh' "${STUB_LOG}"
}

@test "a host name that looks like an ssh option is refused (ZZ-6, 1.0.0 bug)" {
    write_config job.conf 'SHOSTFQDN=-oProxyCommand=touch'
    run "${SCRIPT}"
    assert_failure 1
    grep -qF 'is not a valid host name or address.' "${LOGGER_LOG}"
    refute_grep '^ssh' "${STUB_LOG}"
}

@test "a non-numeric SSHPORT is refused (ZZ-6, 1.0.0 bug)" {
    write_config job.conf 'SSHPORT=22 -oX=y'
    run "${SCRIPT}"
    assert_failure 1
    grep -qF 'is not a port number from 1 to 65535.' "${LOGGER_LOG}"
}

@test "SSHPORT 0 and 65536 are refused, 1 and 65535 accepted (ZZ-6)" {
    local VALUE
    for VALUE in 0 65536 99999; do
        assert_refused "SSHPORT=${VALUE}" "SSHPORT (${VALUE}) is not a port number from 1 to 65535."
    done
    for VALUE in 1 65535; do
        : > "${STUB_LOG}"
        write_config job.conf "SSHPORT=${VALUE}"
        run "${SCRIPT}"
        assert_success
        grep -qF "ssh -p ${VALUE} -o BatchMode=yes -- root@src.example.com" "${STUB_LOG}"
    done
}

@test "an SUSER that isn't a user name is refused (ZZ-6)" {
    assert_refused 'SUSER=-oProxyCommand=x' 'SUSER (-oProxyCommand=x) is not a valid user name.'
    assert_refused 'SUSER=root;id' 'SUSER (root;id) is not a valid user name.'
    assert_refused 'SUSER=a b' 'SUSER (a b) is not a valid user name.'
}

@test "an invalid DZPOOL is refused (ZZ-6)" {
    assert_refused 'DZPOOL=-tgtpool' 'DZPOOL (-tgtpool) is not a valid ZFS name.'
    assert_refused 'DZPOOL=tgt pool' 'DZPOOL (tgt pool) is not a valid ZFS name.'
    assert_refused 'DZPOOL=tgtpool/' 'DZPOOL (tgtpool/) is not a valid ZFS name.'
}

@test "SCOMPRESSION, SDEDUP, SVOLBLOCKSIZE and SSIZE with shell or option text are refused (ZZ-6)" {
    assert_refused 'SCOMPRESSION=on;id' 'SCOMPRESSION (on;id) is not a valid compression setting.'
    assert_refused 'SCOMPRESSION=on -o x=y' 'SCOMPRESSION (on -o x=y) is not a valid compression setting.'
    assert_refused 'SDEDUP=off;id' 'SDEDUP (off;id) is not a valid deduplication setting.'
    assert_refused 'SDEDUP=off x' 'SDEDUP (off x) is not a valid deduplication setting.'
    assert_refused 'SVOLBLOCKSIZE=k64' 'SVOLBLOCKSIZE (k64) is not a valid block size.'
    assert_refused 'SVOLBLOCKSIZE=64k;id' 'SVOLBLOCKSIZE (64k;id) is not a valid block size.'
    assert_refused 'SSIZE=GB' 'SSIZE (GB) is not a valid size.'
    assert_refused 'SSIZE=1GB;id' 'SSIZE (1GB;id) is not a valid size.'
}

@test "valid settings in the documented forms are accepted" {
    write_config job.conf SCOMPRESSION=zstd-3 SDEDUP=sha256,verify SVOLBLOCKSIZE=16384 SSIZE=1.5T SUSER=zfs.backup_1
    run "${SCRIPT}"
    assert_success
    grep -qF 'zfs create -s -o compression=zstd-3 -o dedup=sha256,verify -o volblocksize=16384 -V 1.5T srcpool/vol' "${STUB_LOG}"
}

# --- Locking (ZZ-7) ---------------------------------------------------------------

@test "a second run while another holds the lock exits 1 and changes nothing (ZZ-7, 1.0.0 bug)" {
    write_config job.conf
    exec 8> "${OZO_ZNAP_AND_ZHIP_LOCKFILE}"
    flock -n 8
    run "${SCRIPT}"
    exec 8>&-
    assert_failure 1
    grep -qF 'Another run is in progress' "${LOGGER_LOG}"
    refute_grep '^ssh' "${STUB_LOG}"
}

@test "the lock is released when a run ends" {
    write_config job.conf
    run "${SCRIPT}"
    assert_success
    run flock -n "${OZO_ZNAP_AND_ZHIP_LOCKFILE}" true
    assert_success
}

# --- Testability --------------------------------------------------------------------

@test "sourcing the script defines its functions without running it (1.0.0 bug)" {
    write_config job.conf
    run bash -c 'source "$1" && declare -F ozo-znap-and-zhip > /dev/null && echo sourced' _ "${SCRIPT}"
    assert_success
    assert_output "sourced"
    [[ ! -s "${LOGGER_LOG}" ]]
}
