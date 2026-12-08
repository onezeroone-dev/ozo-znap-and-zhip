#!/usr/bin/env bats
# Integration tests for a source reached as an unprivileged user (README "Use
# an unprivileged user on the source"): ZFS delegation plus the forced-command
# guard, set up on the source exactly as the README says, with the guard
# extracted from the README. Run only when asked:
#   OZO_ZZ_INTEGRATION=1 bats tests/integration
# Besides what integration_helper.bash needs, these tests create a user named
# ozotest-zzsrc and install the guard as /usr/local/sbin/ozotest-zz-guard on
# the source, and remove both afterwards. They need root's public key on the
# target (OZO_ZZ_TARGET_PUBKEY, default /root/.ssh/id_ed25519.pub).

load integration_helper

DUSER="ozotest-zzsrc"
GUARDFILE="/usr/local/sbin/ozotest-zz-guard"
PUBKEY="${OZO_ZZ_TARGET_PUBKEY:-/root/.ssh/id_ed25519.pub}"

# as_user ARGS...: ssh to the source as the unprivileged user, as the script does
as_user() { ssh -o BatchMode=yes -- "${DUSER}@${SRCHOST}" "$@"; }

setup() {
    integration_setup
    CREATED_USER=""
    [[ -f "${PUBKEY}" ]] || fail "no public key at ${PUBKEY}; set OZO_ZZ_TARGET_PUBKEY"
    if on_source "getent passwd ${DUSER}" > /dev/null; then
        fail "a user named ${DUSER} already exists on ${SRCHOST}; clean up by hand first"
    fi
    if on_source "test -e ${GUARDFILE}"; then
        fail "${GUARDFILE} already exists on ${SRCHOST}; clean up by hand first"
    fi
    # Another dataset on the source, which the user must never touch
    on_source "zfs create -s -V 16M ${SRCPOOL}/other && zfs snapshot ${SRCPOOL}/other@keep"
    # README step 1: the operator creates the zvol
    on_source "zfs create -s -o compression=on -o dedup=off -o volblocksize=64k -V 64M ${SRCPOOL}/vol"
    # Step 2: the user, with password "*" and a home owned by root
    on_source "useradd --system --create-home --shell /bin/sh ${DUSER}"
    CREATED_USER="yes"
    on_source "usermod -p '*' ${DUSER} && chown root:root ~${DUSER} && chmod 0755 ~${DUSER}"
    # Step 3: the delegation, on the zvol only, and the snapshot limit for SHISTORY=2 (SHISTORY + 1)
    on_source "zfs allow -u ${DUSER} snapshot,send,destroy,mount ${SRCPOOL}/vol && zfs set snapshot_limit=3 ${SRCPOOL}/vol"
    # Step 4: the guard, as the README gives it
    sh "${BATS_TEST_DIRNAME}/../extract-guard.sh" "${BATS_TEST_DIRNAME}/../../README.md" \
        | on_source "cat > ${GUARDFILE} && chown root:root ${GUARDFILE} && chmod 0755 ${GUARDFILE}"
    # Step 5: the target's key with restrict, from= (the target's address as the source sees it) and the forced command
    local ADDRESS
    # shellcheck disable=SC2016 # expanded on the source
    ADDRESS="$(on_source 'echo "${SSH_CLIENT%% *}"')"
    printf 'restrict,from="%s",command="%s %s" %s\n' "${ADDRESS}" "${GUARDFILE}" "${SRCPOOL}/vol" "$(cat "${PUBKEY}")" \
        | on_source "install -d -m 0755 -o root -g root ~${DUSER}/.ssh && cat >> ~${DUSER}/.ssh/authorized_keys && chown root:root ~${DUSER}/.ssh/authorized_keys && chmod 0644 ~${DUSER}/.ssh/authorized_keys"
}

teardown() {
    if [[ "${OZO_ZZ_INTEGRATION:-}" == "1" && "$(id -u)" == "0" && "${CREATED_USER:-}" == "yes" ]]; then
        # Each login starts a systemd user manager that outlives it for a while,
        # and userdel refuses a user with processes: end them first. userdel -r
        # won't remove a home directory the user doesn't own, so remove it too.
        on_source "rm -f ${GUARDFILE}; loginctl terminate-user ${DUSER} 2> /dev/null; for I in 1 2 3 4 5 6 7 8 9 10; do pgrep -u ${DUSER} > /dev/null || break; sleep 1; done; userdel -r ${DUSER} > /dev/null 2>&1; rm -rf -- /home/${DUSER}; ! getent passwd ${DUSER} > /dev/null" \
            || echo "teardown: couldn't remove the user ${DUSER} on ${SRCHOST}; remove it by hand" >&2
    fi
    # Destroying the pools also removes the zfs allow grants
    integration_teardown
}

@test "unprivileged source: moving from root, cycles, pruning at both ends and a restore" {
    # An existing setup as root: the first run ships @origin and one incremental
    write_config
    run "${SCRIPT}"
    assert_success
    # Then the README's move to the unprivileged user
    write_config "SUSER=${DUSER}"
    local -a SUMS=()
    local RUN START
    START="$(on_source date +%s)"
    for RUN in 1 2 3 4; do
        SUMS[RUN]="$(write_source_data $(( RUN * 4 )) 4)"
        sleep 1
        run "${SCRIPT}"
        assert_success
    done
    # The guard refused nothing the script sent
    run on_source journalctl -t ozo-znap-and-zhip-guard --since "@${START}" --no-pager -o cat
    refute_output --partial "refused"
    # Retention: SHISTORY=2 and DHISTORY=3; the user pruned the snapshots root made, @origin included
    run source_managed_snapshots "${SRCPOOL}/vol"
    assert_success
    [[ "${#lines[@]}" -eq 2 ]]
    run on_source zfs list -H -o name "${SRCPOOL}/vol@origin"
    assert_failure
    run managed_snapshots "${TGTPOOL}/${SRCHOST}/vol"
    assert_success
    [[ "${#lines[@]}" -eq 3 ]]
    local NEWEST="${lines[2]}"
    # Restore on the target with a clone: the newest snapshot holds run 4's data
    zfs clone "${NEWEST}" "${TGTPOOL}/restore-newest"
    udevadm settle
    run sha256sum "/dev/zvol/${TGTPOOL}/restore-newest"
    assert_output --partial "${SUMS[4]}"
    zfs destroy "${TGTPOOL}/restore-newest"
    # Restore to the source needs administrator access (the guard refuses zfs receive)
    zfs send "${NEWEST}" | on_source zfs recv -u "${SRCPOOL}/restored"
    run on_source "udevadm settle; sha256sum /dev/zvol/${SRCPOOL}/restored"
    assert_output --partial "${SUMS[4]}"
}

@test "unprivileged source: the guard refuses everything else, and nothing changes" {
    write_config "SUSER=${DUSER}"
    run "${SCRIPT}"
    assert_success
    local BEFORE START CMD
    BEFORE="$(on_source zfs list -H -t all -o name,guid -r "${SRCPOOL}")"
    START="$(on_source date +%s)"
    for CMD in \
        "id" \
        "sh -c id" \
        "/bin/sh" \
        "zfs destroy ${SRCPOOL}/vol" \
        "zfs destroy -r ${SRCPOOL}/vol" \
        "zfs destroy -R ${SRCPOOL}/vol@origin" \
        "zfs destroy ${SRCPOOL}/vol@%" \
        "zfs destroy ${SRCPOOL}/other@keep" \
        "zfs snapshot ${SRCPOOL}/other@x" \
        "zfs send -p ${SRCPOOL}/other@keep" \
        "zfs recv ${SRCPOOL}/evil" \
        "zfs create -s -V 1M ${SRCPOOL}/evil" \
        "zfs rollback -r ${SRCPOOL}/vol@origin" \
        "zfs set readonly=on ${SRCPOOL}/vol" \
        "zfs list -H -o name ${SRCPOOL}/vol; touch /var/tmp/ozotest-zz-pwned" \
        "true && touch /var/tmp/ozotest-zz-pwned" \
        "zfs list -H -o name \$(touch /var/tmp/ozotest-zz-pwned)"
    do
        run as_user "${CMD}" < /dev/null
        if [[ "${status}" -eq 0 || "${output}" != *"refused"* ]]; then
            fail "not refused (status ${status}): ${CMD}: ${output}"
        fi
    done
    # No command at all (an interactive login), and a login with a terminal
    run ssh -T -o BatchMode=yes -- "${DUSER}@${SRCHOST}" < /dev/null
    assert_failure
    assert_output --partial "refused"
    # restrict refuses the terminal, and the client, told to insist on one, gives up
    run ssh -tt -o BatchMode=yes -- "${DUSER}@${SRCHOST}" id < /dev/null
    assert_failure
    assert_output --partial "PTY allocation request failed"
    refute_output --partial "uid="
    # The user can't change its own key file or move its .ssh (all owned by root)
    run on_source "runuser -u ${DUSER} -- sh -c 'echo ssh-ed25519 AAAA-extra >> ~/.ssh/authorized_keys'"
    assert_failure
    run on_source "runuser -u ${DUSER} -- sh -c 'mv ~/.ssh ~/.ssh-moved'"
    assert_failure
    run on_source "stat -c '%U:%G %a' ~${DUSER} ~${DUSER}/.ssh ~${DUSER}/.ssh/authorized_keys"
    assert_output "$(printf 'root:root 755\nroot:root 755\nroot:root 644')"
    # Nothing on the source changed
    run on_source zfs list -H -t all -o name,guid -r "${SRCPOOL}"
    assert_output "${BEFORE}"
    run on_source test -e /var/tmp/ozotest-zz-pwned
    assert_failure
    # And every refusal is in the source's log
    run on_source journalctl -t ozo-znap-and-zhip-guard --since "@${START}" --no-pager -o cat
    assert_output --partial "refused: zfs destroy -r ${SRCPOOL}/vol"
    assert_output --partial "refused: zfs recv ${SRCPOOL}/evil"
}

@test "unprivileged source: the delegation alone keeps the user to its zvol, except destroying it" {
    local AS="runuser -u ${DUSER} -- zfs"
    run on_source "${AS} snapshot ${SRCPOOL}/other@x"
    assert_failure
    run on_source "${AS} destroy ${SRCPOOL}/other@keep"
    assert_failure
    run on_source "${AS} create -s -V 1M ${SRCPOOL}/evil"
    assert_failure
    run on_source "${AS} set readonly=on ${SRCPOOL}/vol"
    assert_failure
    on_source "zfs snapshot ${SRCPOOL}/vol@a"
    run on_source "${AS} rollback ${SRCPOOL}/vol@a"
    assert_failure
    run on_source "${AS} hold keep ${SRCPOOL}/vol@a"
    assert_failure
    run on_source "${AS} send -R ${SRCPOOL}/vol@a > /dev/null"
    assert_failure
    # What the delegation allows: its own zvol's snapshots
    run on_source "${AS} snapshot ${SRCPOOL}/vol@b && ${AS} send -p -i ${SRCPOOL}/vol@a ${SRCPOOL}/vol@b > /dev/null && ${AS} destroy ${SRCPOOL}/vol@a"
    assert_success
    # Why the guard is needed: delegated destroy also destroys the zvol itself
    # (ZFS 2.2 and 2.3). If this ever fails, ZFS has tightened delegation.
    run on_source "${AS} destroy -r ${SRCPOOL}/vol"
    assert_success
    run on_source zfs list -H -o name "${SRCPOOL}/vol"
    assert_failure
}

@test "unprivileged source: a missing zvol isn't created, and the run says why" {
    on_source "zfs destroy ${SRCPOOL}/vol"
    write_config "SUSER=${DUSER}"
    local START SSTART
    START="$(date +%s)"
    SSTART="$(on_source date +%s)"
    run "${SCRIPT}"
    assert_failure 1
    run journalctl -t ozo-znap-and-zhip --since "@${START}" --no-pager -o cat
    assert_output --partial "Unable to create ${SRCPOOL}/vol on ${SRCHOST}."
    assert_output --partial "ozo-znap-and-zhip-guard: refused: zfs create"
    run on_source journalctl -t ozo-znap-and-zhip-guard --since "@${SSTART}" --no-pager -o cat
    assert_output --partial "refused: zfs create -s -o compression=on"
    run on_source zfs list -H -o name "${SRCPOOL}/vol"
    assert_failure
}

@test "unprivileged source: snapshot_limit stops the user making more snapshots" {
    # setup set snapshot_limit=3, as the README says for SHISTORY=2
    local N
    for N in 1 2 3; do
        run as_user "zfs snapshot ${SRCPOOL}/vol@n${N}" < /dev/null
        assert_success
    done
    run as_user "zfs snapshot ${SRCPOOL}/vol@n4" < /dev/null
    assert_failure
    assert_output --partial "out of space"
    run on_source zfs get -H -o value snapshot_count "${SRCPOOL}/vol"
    assert_output "3"
    # The user can't raise the limit (the guard refuses zfs set; so does the delegation, as the third test shows)
    run as_user "zfs set snapshot_limit=none ${SRCPOOL}/vol" < /dev/null
    assert_failure
    run on_source "runuser -u ${DUSER} -- zfs set snapshot_limit=none ${SRCPOOL}/vol"
    assert_failure
    # The limit doesn't bind root
    on_source "zfs snapshot ${SRCPOOL}/vol@byroot"
}
