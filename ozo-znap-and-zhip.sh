#!/bin/bash
# Script Name: ozo-znap-and-zhip.sh
# Version    : 2.0.1
# Description: This script automates the use of zfs send|receive to take and ship snapshots of ZFS file systems over SSH and performs snapshot maintenance. It also provides a means of creating ZFS filesystems on source systems and performing an origin (initial) snapshot that serves as the basis for all future incremental snapshots.
# Usage      : /usr/sbin/ozo-znap-and-zhip.sh
# Author     : Andy Lievertz <alievertz@onezeroone.dev>
# Link       : https://github.com/onezeroone-dev/ozo-znap-and-zhip/blob/main/README.md
# Copyright  : Copyright (C) 2023-2026 Andy Lievertz
# License    : GNU General Public License, version 2 only (GPL-2.0-only). This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License version 2 as published by the Free Software Foundation. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the LICENSE file or https://www.gnu.org/licenses/old-licenses/gpl-2.0.html for details.
# SPDX-License-Identifier: GPL-2.0-only

# CONSTANTS
# Set the syslog tag for every message this script logs
OZO_LOG_TAG="ozo-znap-and-zhip"
# Set the variables a job configuration file may set; each is unset before the next file is sourced, so values can't leak between jobs
OZO_JOB_VARIABLES=(SSHPORT SUSER SHOSTFQDN SZPOOL SZVOL SCOMPRESSION SDEDUP SVOLBLOCKSIZE SSIZE SHISTORY DZPOOL DHISTORY)
# Set the variables derived from a job configuration while it runs
OZO_DERIVED_VARIABLES=(DZFOLDER DRECEIVED SSNAPLAST SSNAPSHOT SSENDOPTS)

# FUNCTIONS
function ozo-log {
    # Function   : ozo-log
    # Description: Logs output to the system log.
    # Arguments  :
    #   LEVEL    : The log level. Allowed values are "err", "info", or "warning". Defaults to "info".
    #   MESSAGE  : The message to log.

    # Determine if MESSAGE is not null
    if [[ -n "${MESSAGE:-}" ]]
    then
        # Message is not null; log the MESSAGE with LEVEL, defaulting to "info"
        logger -p "local0.${LEVEL:-info}" -t "${OZO_LOG_TAG}" -- "${MESSAGE}"
    fi
}

function ozo-ssh {
    # Function   : ozo-ssh
    # Description: Runs a command on the source host over SSH with keys only (BatchMode, so it never waits for a password prompt). Returns the exit status of ssh.
    # Arguments  :
    #   $@       : The remote command and its arguments.
    # Run the command on the source as SUSER
    ssh -p "${SSHPORT}" -o BatchMode=yes -- "${SUSER}@${SHOSTFQDN}" "$@"
}

function ozo-is-zfs-name {
    # Function   : ozo-is-zfs-name
    # Description: Returns 0 (TRUE) if the argument is a safe ZFS pool or dataset name (components of letters, digits, "_", ".", ":" and "-", separated by "/", not starting with "-") and 1 (FALSE) otherwise.
    # Return whether the name matches the safe pattern
    [[ "${1}" =~ ^[A-Za-z0-9_][A-Za-z0-9_.:-]*(/[A-Za-z0-9_.:-]+)*$ ]]
}

function ozo-check-file-permissions {
    # Function   : ozo-check-file-permissions
    # Description: Checks that a configuration file or directory is owned by root and not writable by group or others, because configuration files are run as code by root. Returns 0 (TRUE) if safe and 1 (FALSE) otherwise.
    # Arguments  :
    #   $1       : The path to check.
    # Control variables
    local FILEPATH="${1}"
    local OWNERMODE OWNER MODE
    # Determine if the owner and mode can't be read
    if ! OWNERMODE="$(stat -L -c '%u %a' -- "${FILEPATH}")"
    then
        # Owner and mode can't be read; log and return
        LEVEL="err" MESSAGE="Unable to read the owner and mode of ${FILEPATH}; skipping it." ozo-log
        return 1
    fi
    # Split the owner and the mode
    read -r OWNER MODE <<< "${OWNERMODE}"
    # Determine if the owner is not root
    if [[ "${OWNER}" != "0" ]]
    then
        # Owner is not root; log and return
        LEVEL="err" MESSAGE="${FILEPATH} is not owned by root; refusing to use it." ozo-log
        return 1
    fi
    # Determine if group or others can write to it
    if (( 8#${MODE} & 8#022 ))
    then
        # File is writable by group or others; log and return
        LEVEL="err" MESSAGE="${FILEPATH} is writable by group or others (mode ${MODE}); refusing to use it." ozo-log
        return 1
    fi
    # Return
    return 0
}

function ozo-reset-job-variables {
    # Function   : ozo-reset-job-variables
    # Description: Unsets every job and derived variable so that values from one configuration file can't leak into the next.
    # Unset the job and derived variables
    unset "${OZO_JOB_VARIABLES[@]}" "${OZO_DERIVED_VARIABLES[@]}"
}

function ozo-validate-values {
    # Function   : ozo-validate-values
    # Description: Checks that every job variable is set and has a safe, well-formed value, because the values are passed to a root shell on the source. Returns 0 (TRUE) if all checks pass and 1 (FALSE) if any check fails.
    # Control variable
    local RETURN=0
    local USERDEFVAR
    # Iterate over the required user-defined variables
    for USERDEFVAR in SUSER SHOSTFQDN SZPOOL SZVOL SCOMPRESSION SDEDUP SVOLBLOCKSIZE SSIZE SHISTORY DZPOOL DHISTORY
    do
        # Determine if the variable is not set
        if [[ -z "${!USERDEFVAR:-}" ]]
        then
            # Variable is not set; log
            LEVEL="err" MESSAGE="User-defined variable ${USERDEFVAR} is not set." ozo-log
            RETURN=1
        fi
    done
    # Determine if any variable is missing; stop here so that the checks below only report bad values
    if [[ ${RETURN} -ne 0 ]]
    then
        # A variable is missing; return
        return ${RETURN}
    fi
    # Determine if SSHPORT is not a port number from 1 to 65535
    if ! [[ "${SSHPORT}" =~ ^[0-9]{1,5}$ ]] || (( 10#${SSHPORT} < 1 || 10#${SSHPORT} > 65535 ))
    then
        # SSHPORT is not a port number; log
        LEVEL="err" MESSAGE="SSHPORT (${SSHPORT}) is not a port number from 1 to 65535." ozo-log
        RETURN=1
    fi
    # Determine if SUSER is not a valid user name
    if ! [[ "${SUSER}" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]]
    then
        # SUSER is not a valid user name; log
        LEVEL="err" MESSAGE="SUSER (${SUSER}) is not a valid user name." ozo-log
        RETURN=1
    fi
    # Determine if SHOSTFQDN is not a valid host name or address
    if ! [[ "${SHOSTFQDN}" =~ ^[A-Za-z0-9_][A-Za-z0-9_.:-]*$ ]]
    then
        # SHOSTFQDN is not a valid host name or address; log
        LEVEL="err" MESSAGE="SHOSTFQDN (${SHOSTFQDN}) is not a valid host name or address." ozo-log
        RETURN=1
    fi
    # Iterate over the ZFS name variables
    for USERDEFVAR in SZPOOL SZVOL DZPOOL
    do
        # Determine if the value is not a safe ZFS name
        if ! ozo-is-zfs-name "${!USERDEFVAR}"
        then
            # Value is not a safe ZFS name; log
            LEVEL="err" MESSAGE="${USERDEFVAR} (${!USERDEFVAR}) is not a valid ZFS name." ozo-log
            RETURN=1
        fi
    done
    # Determine if SCOMPRESSION is not a valid compression setting
    if ! [[ "${SCOMPRESSION}" =~ ^[A-Za-z0-9_-]+$ ]]
    then
        # SCOMPRESSION is not valid; log
        LEVEL="err" MESSAGE="SCOMPRESSION (${SCOMPRESSION}) is not a valid compression setting." ozo-log
        RETURN=1
    fi
    # Determine if SDEDUP is not a valid deduplication setting
    if ! [[ "${SDEDUP}" =~ ^[A-Za-z0-9_,-]+$ ]]
    then
        # SDEDUP is not valid; log
        LEVEL="err" MESSAGE="SDEDUP (${SDEDUP}) is not a valid deduplication setting." ozo-log
        RETURN=1
    fi
    # Determine if SVOLBLOCKSIZE is not a valid block size
    if ! [[ "${SVOLBLOCKSIZE}" =~ ^[0-9]+[A-Za-z]*$ ]]
    then
        # SVOLBLOCKSIZE is not valid; log
        LEVEL="err" MESSAGE="SVOLBLOCKSIZE (${SVOLBLOCKSIZE}) is not a valid block size." ozo-log
        RETURN=1
    fi
    # Determine if SSIZE is not a valid size
    if ! [[ "${SSIZE}" =~ ^[0-9]+(\.[0-9]+)?[A-Za-z]*$ ]]
    then
        # SSIZE is not valid; log
        LEVEL="err" MESSAGE="SSIZE (${SSIZE}) is not a valid size." ozo-log
        RETURN=1
    fi
    # Iterate over the history variables
    for USERDEFVAR in SHISTORY DHISTORY
    do
        # Determine if the history is not a whole number of at least 1, which keeps the newest snapshot (the next incremental base)
        if ! [[ "${!USERDEFVAR}" =~ ^[0-9]+$ ]] || (( 10#${!USERDEFVAR} < 1 ))
        then
            # History is not valid; log
            LEVEL="err" MESSAGE="${USERDEFVAR} (${!USERDEFVAR}) must be a whole number of at least 1." ozo-log
            RETURN=1
        fi
    done
    # Return
    return ${RETURN}
}

function ozo-validate-configuration {
    # Function   : ozo-validate-configuration
    # Description: Performs a series of configuration checks and creates the local parent dataset for this source if it is missing. Returns 0 (TRUE) if all checks pass and 1 (FALSE) if any check fails.

    # Determine if the values are missing or malformed; nothing else is safe to run if so
    if ! ozo-validate-values
    then
        # Values are missing or malformed; return
        return 1
    fi
    # Determine if user is not root
    if [[ "$(id -u)" != "0" ]]
    then
        # User is not root; log and return
        LEVEL="err" MESSAGE="Please run this script as root." ozo-log
        return 1
    fi
    # Determine if the local ZFS binary does not exist
    if ! command -v zfs > /dev/null
    then
        # Local ZFS binary does not exist; log and return
        LEVEL="err" MESSAGE="Local system is missing ZFS." ozo-log
        return 1
    fi
    # Determine if the SSH binary does not exist
    if ! command -v ssh > /dev/null
    then
        # SSH binary does not exist; log and return
        LEVEL="err" MESSAGE="Local system is missing SSH." ozo-log
        return 1
    fi
    # Determine if SSH with keys is not possible
    if ! ozo-ssh true
    then
        # SSH with keys is not possible; log and return
        LEVEL="err" MESSAGE="Unable to SSH to ${SHOSTFQDN} with keys." ozo-log
        return 1
    fi
    # Determine if the remote system does not have ZFS
    if ! ozo-ssh command -v zfs > /dev/null
    then
        # Remote system does not have ZFS; log and return
        LEVEL="err" MESSAGE="Remote host ${SHOSTFQDN} is missing ZFS." ozo-log
        return 1
    fi
    # Determine if local zfolder does not exist
    if ! zfs list -H -o name "${DZPOOL}/${DZFOLDER}" > /dev/null
    then
        # Local zfolder does not exist; determine if creating it unmountable succeeds, so that nothing received below it is ever mounted
        if zfs create -o canmount=off -o mountpoint=none "${DZPOOL}/${DZFOLDER}"
        then
            # Success; log
            LEVEL="info" MESSAGE="Created local zfolder ${DZPOOL}/${DZFOLDER}." ozo-log
        else
            # Failure; log and return
            LEVEL="err" MESSAGE="Unable to create local zfolder ${DZPOOL}/${DZFOLDER}." ozo-log
            return 1
        fi
    fi
    # Return
    return 0
}

function ozo-verify-szvol {
    # Function   : ozo-verify-szvol
    # Description: Checks if the source ZVOL exists and attempts to create if missing. Returns 0 (TRUE) if ZVOL exists or is successfully created and 1 (FALSE) if unable to create.

    # Control variable
    local RETURN=0
    # Determine if Zvol exists on source
    if ozo-ssh zfs list -H -o name "${SZPOOL}/${SZVOL}" > /dev/null
    then
        # Zvol exists; log
        LEVEL="info" MESSAGE="Found ${SZPOOL}/${SZVOL} on ${SHOSTFQDN}." ozo-log
    else
        # Zvol does not exist; determine if attempt to create succeeds
        if ozo-ssh zfs create -s -o "compression=${SCOMPRESSION}" -o "dedup=${SDEDUP}" -o "volblocksize=${SVOLBLOCKSIZE}" -V "${SSIZE}" "${SZPOOL}/${SZVOL}"
        then
            # Success; log
            LEVEL="info" MESSAGE="Created ZVOL ${SZPOOL}/${SZVOL} on ${SHOSTFQDN}." ozo-log
        else
            # Failure; log
            LEVEL="err" MESSAGE="Unable to create ${SZPOOL}/${SZVOL} on ${SHOSTFQDN}." ozo-log
            RETURN=1
        fi
    fi
    # Return
    return ${RETURN}
}

function ozo-sznap {
    # Function   : ozo-sznap
    # Description: Creates a snapshot on the source using ssh. Returns 0 (TRUE) on successful creation and 1 (FALSE) on failure.
    # Arguments  :
    #   SSNAPSHOT: The name of the snapshot to create.

    # Control variable
    local RETURN=0
    # Determine if attempt to create snapshot is successful
    if ozo-ssh zfs snapshot "${SSNAPSHOT}"
    then
        # Success; log
        LEVEL="info" MESSAGE="Created snapshot ${SSNAPSHOT} on ${SHOSTFQDN}." ozo-log
    else
        # Failure; log
        LEVEL="err" MESSAGE="Failed to create snapshot ${SSNAPSHOT} on ${SHOSTFQDN}." ozo-log
        RETURN=1
    fi
    # Return
    return ${RETURN}
}

function ozo-szhip {
    # Function   : ozo-szhip
    # Description: Ships a snapshot from the source into DZPOOL/DZFOLDER. The receive never mounts what it receives, ignores the source's mount and share properties, and makes the received dataset read-only, so a source can't use its stream to change the target. Returns 0 (TRUE) on successful shipping and 1 (FALSE) on failure.
    # Arguments  :
    #   SSENDOPTS: The zfs send options, separated by spaces: "-p" for a full send or "-p -i" for an incremental send.
    #   SSNAPLAST: The incremental base snapshot (empty for a full send).
    #   SSNAPSHOT: The snapshot to send.

    # Control variable
    local RETURN=0
    local -a SENDARGS=()
    local -a PIPESTATUSES=()
    # Build the zfs send arguments from SSENDOPTS
    read -r -a SENDARGS <<< "${SSENDOPTS}"
    # Determine if there is an incremental base
    if [[ -n "${SSNAPLAST:-}" ]]
    then
        # Incremental base exists; add it
        SENDARGS+=("${SSNAPLAST}")
    fi
    # Add the snapshot to send
    SENDARGS+=("${SSNAPSHOT}")
    # Log
    LEVEL="info" MESSAGE="Attempting to ship snapshot ${SSNAPSHOT} from ${SHOSTFQDN} to ${DZPOOL}/${DZFOLDER}." ozo-log
    # Ship the snapshot from the source to the target
    ozo-ssh zfs send "${SENDARGS[@]}" | zfs recv -u -e -v -x mountpoint -x canmount -x sharenfs -x sharesmb -o readonly=on "${DZPOOL}/${DZFOLDER}"
    # Keep the exit status of both ends of the pipe
    PIPESTATUSES=("${PIPESTATUS[@]}")
    # Determine if both the send and the receive succeeded
    if [[ "${PIPESTATUSES[0]}" == "0" && "${PIPESTATUSES[1]}" == "0" ]]
    then
        # Success; log
        LEVEL="info" MESSAGE="Shipped snapshot ${SSNAPSHOT} from ${SHOSTFQDN} to ${DZPOOL}/${DZFOLDER}." ozo-log
    else
        # Failure; log
        LEVEL="err" MESSAGE="Error shipping snapshot ${SSNAPSHOT} from ${SHOSTFQDN} to ${DZPOOL}/${DZFOLDER} (send status ${PIPESTATUSES[0]}, receive status ${PIPESTATUSES[1]})." ozo-log
        RETURN=1
    fi
    # Return
    return ${RETURN}
}

function ozo-list-ssnapshots {
    # Function   : ozo-list-ssnapshots
    # Description: Prints "name<TAB>guid" for each snapshot of the source Zvol, oldest first. Returns non-zero if the list can't be read.
    # List the source snapshots over SSH
    ozo-ssh zfs list -H -t snapshot -o name,guid -s createtxg -d 1 "${SZPOOL}/${SZVOL}"
}

function ozo-list-dsnapshots {
    # Function   : ozo-list-dsnapshots
    # Description: Prints "name<TAB>guid" for each snapshot of the received Zvol on the target, oldest first. Returns non-zero if the list can't be read.
    # List the target snapshots
    zfs list -H -t snapshot -o name,guid -s createtxg -d 1 "${DRECEIVED}"
}

function ozo-filter-managed-snapshots {
    # Function   : ozo-filter-managed-snapshots
    # Description: Reads "name<TAB>guid" lines and prints the names of the snapshots this script made (DATASET@origin and DATASET@SHOSTFQDN-YYYYmmdd-HHMMSS), keeping their order. Snapshots made by anyone else are left alone by maintenance.
    # Arguments  :
    #   $1       : The dataset whose snapshots are listed.
    # Control variables
    local DATASET="${1}"
    local NAME GUID SNAPNAME
    # Iterate over the name and GUID lines
    while IFS=$'\t' read -r NAME GUID
    do
        # Determine if the line is for another dataset
        if [[ "${NAME}" != "${DATASET}@"* ]]
        then
            # Line is for another dataset; skip it
            continue
        fi
        # Set the snapshot name without the dataset
        SNAPNAME="${NAME#"${DATASET}@"}"
        # Determine if the snapshot is @origin or a SHOSTFQDN-YYYYmmdd-HHMMSS snapshot made by this script
        if [[ "${SNAPNAME}" == "origin" ]] || { [[ "${SNAPNAME}" == "${SHOSTFQDN}-"* ]] && [[ "${SNAPNAME#"${SHOSTFQDN}-"}" =~ ^[0-9]{8}-[0-9]{6}$ ]]; }
        then
            # Snapshot was made by this script; print its name
            printf '%s\n' "${NAME}"
        fi
    done
}

function ozo-find-common-snapshot {
    # Function   : ozo-find-common-snapshot
    # Description: Prints the name, on the source, of the newest source snapshot that the target also has (matched by GUID), which is the only safe base for an incremental send. Returns 0 if found, 1 if there is none, and 2 if either list can't be read.
    # Control variables
    local SLIST DLIST NAME GUID COMMON=""
    local -A DGUIDS=()
    # List the snapshots on both sides; return 2 if either list can't be read
    SLIST="$(ozo-list-ssnapshots)" || return 2
    DLIST="$(ozo-list-dsnapshots)" || return 2
    # Iterate over the target's snapshots to remember every GUID it has
    while IFS=$'\t' read -r NAME GUID
    do
        # Determine if the line has a GUID
        if [[ -n "${GUID}" ]]
        then
            # Line has a GUID; remember it
            DGUIDS["${GUID}"]=1
        fi
    done <<< "${DLIST}"
    # Iterate over the source's snapshots, oldest first; the last match is the newest common snapshot
    while IFS=$'\t' read -r NAME GUID
    do
        # Determine if the target has this GUID
        if [[ -n "${GUID}" && -n "${DGUIDS[${GUID}]:-}" ]]
        then
            # Target has this GUID; remember the name
            COMMON="${NAME}"
        fi
    done <<< "${SLIST}"
    # Determine if no common snapshot was found
    if [[ -z "${COMMON}" ]]
    then
        # No common snapshot; return
        return 1
    fi
    # Print the newest common snapshot
    printf '%s\n' "${COMMON}"
}

function ozo-verify-origin {
    # Function   : ozo-verify-origin
    # Description: Determines if the target already has a copy of the source Zvol, and if not, ships the "@origin" snapshot (creating it first if the source doesn't have one) as the full copy that all later incremental snapshots build on. Returns 0 (TRUE) on success and 1 (FALSE) on failure.

    # Control variable
    local RETURN=0
    # Determine if the target already has the received Zvol
    if zfs list -H -o name "${DRECEIVED}" > /dev/null 2>&1
    then
        # Target has a copy; log and return
        LEVEL="info" MESSAGE="${DRECEIVED} exists on the target; skipping the @origin snap and ship." ozo-log
        return 0
    fi
    # Target has no copy; log
    LEVEL="info" MESSAGE="${DRECEIVED} does not exist on the target; attempting to ship the @origin snapshot of ${SZPOOL}/${SZVOL}." ozo-log
    # Determine if the "@origin" snapshot is missing on the source and the attempt to create it fails
    if ! ozo-ssh zfs list -H -o name -t snapshot "${SZPOOL}/${SZVOL}@origin" > /dev/null 2>&1 && ! SSNAPSHOT="${SZPOOL}/${SZVOL}@origin" ozo-sznap
    then
        # Origin snapshot is missing and can't be created; log and return
        LEVEL="err" MESSAGE="Attempt to create origin snapshot failed." ozo-log
        return 1
    fi
    # Determine if attempt to send fails
    if ! SSENDOPTS="-p" SSNAPLAST="" SSNAPSHOT="${SZPOOL}/${SZVOL}@origin" ozo-szhip
    then
        # Attempt to ship failed; log
        LEVEL="err" MESSAGE="Attempt to ship origin snapshot failed." ozo-log
        RETURN=1
    fi
    # Return
    return ${RETURN}
}

function ozo-znap-and-zhip {
    # Function   : ozo-znap-and-zhip
    # Description: Determines the newest snapshot that the source and the target have in common; takes and ships an incremental snapshot from it. Sets SSNAPSHOT to the new snapshot. Returns 0 (TRUE) on success and 1 (FALSE) on failure.

    # Control variable
    local RETURN=0
    local STATUS=0
    # Find the newest snapshot in common, which is the incremental base
    SSNAPLAST="$(ozo-find-common-snapshot)" || STATUS=$?
    # Determine if there is no snapshot in common
    if [[ ${STATUS} -eq 1 ]]
    then
        # No snapshot in common; log and return
        LEVEL="err" MESSAGE="${SZPOOL}/${SZVOL} on ${SHOSTFQDN} and ${DRECEIVED} have no snapshot in common, so no incremental send is possible. Repair by hand: see the README." ozo-log
        return 1
    # ElseIf determine if either list of snapshots can't be read
    elif [[ ${STATUS} -ne 0 ]]
    then
        # Snapshots can't be listed; log and return
        LEVEL="err" MESSAGE="Unable to list the snapshots of ${SZPOOL}/${SZVOL} on ${SHOSTFQDN} or of ${DRECEIVED}." ozo-log
        return 1
    fi
    # Set the snapshot name, with the time in the Europe/London time zone
    SSNAPSHOT="${SZPOOL}/${SZVOL}@${SHOSTFQDN}-$(TZ='Europe/London' date +%Y%m%d-%H%M%S)"
    # Determine if attempt to snapshot succeeds
    if ozo-sznap
    then
        # Success; log
        LEVEL="info" MESSAGE="Shipping incrementally from ${SSNAPLAST} to ${SSNAPSHOT}." ozo-log
        # Determine if attempt to ship does not succeed
        if ! SSENDOPTS="-p -i" ozo-szhip
        then
            # Attempt to ship failed; log
            LEVEL="err" MESSAGE="Attempt to ship failed." ozo-log
            RETURN=1
        fi
    else
        # Failure; log
        LEVEL="err" MESSAGE="Attempt to snap failed." ozo-log
        RETURN=1
    fi
    # Return
    return ${RETURN}
}

function ozo-prune-snapshots {
    # Function   : ozo-prune-snapshots
    # Description: Destroys the oldest snapshots made by this script on one side, keeping the newest HISTORY of them. Never destroys anything outside DATASET@, nor the snapshot just shipped. Returns 0 (TRUE) on success and 1 (FALSE) if any snapshot can't be listed or destroyed.
    # Arguments  :
    #   $1       : "source" or "target".
    #   $2       : The dataset whose snapshots are pruned.
    #   $3       : The number of snapshots to keep (HISTORY).
    local SIDE="${1}" DATASET="${2}" HISTORY="${3}"
    # Control variables
    local RETURN=0 LIST SNAPSHOT SHIPPED COUNT EXCESS INDEX DESTROYED
    local -a MANAGED=()
    # Set the name of the snapshot just shipped, as named on this side
    SHIPPED="${DATASET}@${SSNAPSHOT##*@}"
    # Determine if this side is the source
    if [[ "${SIDE}" == "source" ]]
    then
        # Side is the source; list its snapshots over SSH
        LIST="$(ozo-list-ssnapshots)" || RETURN=1
    else
        # Side is the target; list its snapshots locally
        LIST="$(ozo-list-dsnapshots)" || RETURN=1
    fi
    # Determine if the list can't be read
    if [[ ${RETURN} -ne 0 ]]
    then
        # List can't be read; log and return
        LEVEL="err" MESSAGE="Unable to list the ${SIDE} snapshots of ${DATASET}; skipping ${SIDE} snapshot maintenance." ozo-log
        return 1
    fi
    # Keep only the snapshots this script made, oldest first, and count them
    mapfile -t MANAGED < <(ozo-filter-managed-snapshots "${DATASET}" <<< "${LIST}")
    COUNT=${#MANAGED[@]}
    # Determine if the count of snapshots is not greater than the desired count
    if (( COUNT <= 10#${HISTORY} ))
    then
        # Count is not greater than HISTORY; log and return
        LEVEL="info" MESSAGE="Number of ${SIDE} snapshots found (${COUNT}) is less than or equal to configured snapshot history value (${HISTORY}); no maintenance required." ozo-log
        return 0
    fi
    # Set the number of snapshots to destroy
    EXCESS=$(( COUNT - 10#${HISTORY} ))
    # Iterate over the oldest snapshots beyond HISTORY
    for (( INDEX = 0; INDEX < EXCESS; INDEX++ ))
    do
        SNAPSHOT="${MANAGED[${INDEX}]}"
        # Determine if the snapshot is outside this dataset or is the snapshot just shipped; never destroy those
        if [[ "${SNAPSHOT}" != "${DATASET}@"?* || "${SNAPSHOT}" == "${SHIPPED}" ]]
        then
            # Snapshot must not be destroyed; log a warning and skip it
            LEVEL="warning" MESSAGE="Not destroying ${SNAPSHOT} on the ${SIDE}." ozo-log
            continue
        fi
        # Assume the destroy succeeds until it fails
        DESTROYED="yes"
        # Determine if this side is the source
        if [[ "${SIDE}" == "source" ]]
        then
            # Side is the source; destroy the snapshot over SSH
            ozo-ssh zfs destroy "${SNAPSHOT}" || DESTROYED="no"
        else
            # Side is the target; destroy the snapshot locally
            zfs destroy "${SNAPSHOT}" || DESTROYED="no"
        fi
        # Determine if the snapshot was destroyed
        if [[ "${DESTROYED}" == "yes" ]]
        then
            # Snapshot was destroyed; log
            LEVEL="info" MESSAGE="Destroyed ${SNAPSHOT} on the ${SIDE}." ozo-log
        else
            # Snapshot was not destroyed; log
            LEVEL="err" MESSAGE="Unable to destroy ${SNAPSHOT} on the ${SIDE} (a hold or a clone may depend on it)." ozo-log
            RETURN=1
        fi
    done
    # Return
    return ${RETURN}
}

function ozo-snapshot-smaintenance {
    # Function   : ozo-snapshot-smaintenance
    # Description: Performs source host snapshot maintenance. Returns 0 (TRUE) on success and 1 (FALSE) on failure.

    # Log
    LEVEL="info" MESSAGE="Beginning source snapshot maintenance." ozo-log
    # Prune the source snapshots
    # shellcheck disable=SC2153 # SHISTORY is set by the sourced configuration file
    ozo-prune-snapshots source "${SZPOOL}/${SZVOL}" "${SHISTORY}"
}

function ozo-snapshot-dmaintenance {
    # Function   : ozo-snapshot-dmaintenance
    # Description: Performs target snapshot maintenance on the received Zvol only. Returns 0 (TRUE) on success and 1 (FALSE) on failure.

    # Log
    LEVEL="info" MESSAGE="Beginning destination snapshot maintenance." ozo-log
    # Prune the target snapshots
    # shellcheck disable=SC2153 # DHISTORY is set by the sourced configuration file
    ozo-prune-snapshots target "${DRECEIVED}" "${DHISTORY}"
}

function ozo-run-job {
    # Function   : ozo-run-job
    # Description: Validates the loaded configuration, then snaps, ships and maintains snapshots for it. Returns 0 (TRUE) on success and 1 (FALSE) on failure.

    # Control variable
    local RETURN=0
    # Determine if the configuration does not validate
    if ! ozo-validate-configuration
    then
        # Configuration failed validation; log and return
        LEVEL="err" MESSAGE="Configuration does not validate." ozo-log
        return 1
    fi
    # Configuration validates; log
    LEVEL="info" MESSAGE="Configuration validates." ozo-log
    # Determine if the source Zvol does not exist and could not be created
    if ! ozo-verify-szvol
    then
        # Source Zvol does not exist and could not be created; log and return
        LEVEL="err" MESSAGE="Source Zvol does not exist or could not be created" ozo-log
        return 1
    fi
    # Source Zvol exists; log
    LEVEL="info" MESSAGE="Source Zvol exists or has been created." ozo-log
    # Determine if the origin snapshot does not verify
    if ! ozo-verify-origin
    then
        # Origin snapshot does not verify; log and return
        LEVEL="err" MESSAGE="Error verifying source origin" ozo-log
        return 1
    fi
    # Origin snapshot verifies; log
    LEVEL="info" MESSAGE="Origin snapshot verified." ozo-log
    # Determine if snap and ship are not successful
    if ! ozo-znap-and-zhip
    then
        # Snap and ship failed; log and return
        LEVEL="err" MESSAGE="Error creating and shipping snapshot." ozo-log
        return 1
    fi
    # Snap and ship succeeded; log
    LEVEL="info" MESSAGE="Created and shipped snapshot." ozo-log
    # Perform source and target maintenance, only after a successful ship
    ozo-snapshot-smaintenance || RETURN=1
    ozo-snapshot-dmaintenance || RETURN=1
    # Return
    return ${RETURN}
}

function ozo-program-loop {
    # Function   : ozo-program-loop
    # Description: Loops through configuration files in CONFDIR and performs the snap, ship, and maintenance. Returns 0 (TRUE) if every job succeeds and 1 (FALSE) if any fails.

    # Control variables
    local RETURN=0
    local CONFIGURATION NOUNSET SOURCED
    local -a CONFIGURATIONS=()
    # Find the configuration files in CONFDIR
    shopt -s nullglob
    CONFIGURATIONS=("${CONFDIR}"/*conf)
    shopt -u nullglob
    # Determine if there are no configuration files
    if [[ ${#CONFIGURATIONS[@]} -eq 0 ]]
    then
        # No configuration files; log and return
        LEVEL="warning" MESSAGE="No configuration files found in ${CONFDIR}; nothing to do." ozo-log
        return 0
    fi
    # Determine if the directory itself is unsafe
    if ! ozo-check-file-permissions "${CONFDIR}"
    then
        # Directory is unsafe; return
        return 1
    fi
    # Iterate over the configuration files
    for CONFIGURATION in "${CONFIGURATIONS[@]}"
    do
        # Reset the job variables so that every job starts from a clean slate
        ozo-reset-job-variables
        # Log the configuration being processed
        LEVEL="info" MESSAGE="Processing configuration ${CONFIGURATION}." ozo-log
        # Determine if the file is not a regular file
        if [[ ! -f "${CONFIGURATION}" ]]
        then
            # File is not a regular file; log and skip it
            LEVEL="err" MESSAGE="${CONFIGURATION} is not a regular file; skipping it." ozo-log
            RETURN=1
            continue
        fi
        # Determine if the file is unsafe to source
        if ! ozo-check-file-permissions "${CONFIGURATION}"
        then
            # File is unsafe; skip it
            RETURN=1
            continue
        fi
        # Turn off nounset while sourcing, because a configuration file may not expect it
        NOUNSET="no"
        # Determine if nounset is on
        if [[ "${-}" == *u* ]]
        then
            # Nounset is on; remember it and turn it off
            NOUNSET="yes"
            set +u
        fi
        # Source the configuration file and remember if it fails
        SOURCED="yes"
        # shellcheck source=/dev/null
        if ! source "${CONFIGURATION}"
        then
            # Sourcing failed; remember it
            SOURCED="no"
        fi
        # Determine if nounset was on
        if [[ "${NOUNSET}" == "yes" ]]
        then
            # Nounset was on; turn it back on
            set -u
        fi
        # Determine if sourcing failed
        if [[ "${SOURCED}" == "no" ]]
        then
            # Sourcing failed; log and skip the file
            LEVEL="err" MESSAGE="Unable to read ${CONFIGURATION}; skipping it." ozo-log
            RETURN=1
            continue
        fi
        # Set the default SSH port and the derived values
        SSHPORT="${SSHPORT:-22}"
        DZFOLDER="${SHOSTFQDN:-}"
        DRECEIVED="${DZPOOL:-}/${DZFOLDER}/${SZVOL##*/}"
        # Determine if the job fails
        if ! ozo-run-job
        then
            # Job failed; log
            LEVEL="err" MESSAGE="Job ${CONFIGURATION} failed." ozo-log
            RETURN=1
        fi
    done
    # Return
    return ${RETURN}
}

function ozo-main {
    # Function   : ozo-main
    # Description: Takes the lock, runs every job with its command output sent to the system log, and returns 0 if every job succeeded and 1 otherwise.
    set -uo pipefail
    # Control variables
    local EXIT=0
    local -a PIPESTATUSES=()
    # Set variables; the environment overrides are for testing
    CONFDIR="${OZO_ZNAP_AND_ZHIP_CONFDIR:-/etc/ozo-znap-and-zhip.conf.d}"
    LOCKFILE="${OZO_ZNAP_AND_ZHIP_LOCKFILE:-/run/ozo-znap-and-zhip.lock}"
    # Log a process start message
    LEVEL="info" MESSAGE="OZO Znap and Zhip process starting." ozo-log
    # Determine if user is not root
    if [[ "$(id -u)" != "0" ]]
    then
        # User is not root; log and return
        LEVEL="err" MESSAGE="Please run this script as root." ozo-log
        return 1
    fi
    # Determine if the lock file can't be opened
    if ! exec 9> "${LOCKFILE}"
    then
        # Lock file can't be opened; log and return
        LEVEL="err" MESSAGE="Unable to open lock file ${LOCKFILE}." ozo-log
        return 1
    fi
    # Determine if another run holds the lock; overlapping runs could destroy each other's incremental base
    if ! flock -n 9
    then
        # Another run holds the lock; log and return
        LEVEL="err" MESSAGE="Another run is in progress (lock ${LOCKFILE} is held); exiting." ozo-log
        return 1
    fi
    # Run the jobs, sending command output (zfs and ssh messages) to the system log
    ozo-program-loop 2>&1 | logger -p local0.notice -t "${OZO_LOG_TAG}"
    # Keep the exit status of the job loop
    PIPESTATUSES=("${PIPESTATUS[@]}")
    # Determine if every job succeeded
    if [[ "${PIPESTATUSES[0]}" == "0" ]]
    then
        # Every job succeeded; log
        LEVEL="info" MESSAGE="Finished with success." ozo-log
    else
        # A job failed; log and set the exit status
        LEVEL="err" MESSAGE="Finished with errors." ozo-log
        EXIT=1
    fi
    # Log a process complete message
    LEVEL="info" MESSAGE="OZO Znap and Zhip process complete." ozo-log
    # Return
    return ${EXIT}
}

# MAIN
# Run only when executed, not when sourced (the tests source this file to reach the functions)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]
then
    ozo-main "$@"
    exit $?
fi
