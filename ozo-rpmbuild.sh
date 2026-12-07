#!/bin/bash
# Script Name: ozo-rpmbuild.sh
# Version    : 2.0.0
# Description: Packs the source tarball, lints the spec, and builds and signs the ozo-znap-and-zhip RPM on an Enterprise Linux build host. Run it from the root of the source tree, which may be a git checkout or an extracted release tarball: bash ozo-rpmbuild.sh
# Author     : Andy Lievertz <alievertz@onezeroone.dev>
# Copyright  : Copyright (C) 2023-2026 Andy Lievertz
# License    : GNU General Public License, version 2 only (GPL-2.0-only). This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License version 2 as published by the Free Software Foundation. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the LICENSE file or https://www.gnu.org/licenses/old-licenses/gpl-2.0.html for details.
# SPDX-License-Identifier: GPL-2.0-only
# Environment: for test builds only, and unset on the build hosts: OZO_RPMBUILD_TOPDIR, the rpmbuild tree to use instead of /srv/rpmbuild (always passed to rpmbuild as %_topdir, so the build uses the tree this script filled); OZO_RPMBUILD_NOSIGN=1 skips "rpm --addsign" (unsigned test build).
set -euo pipefail

# Set variables
NAME="ozo-znap-and-zhip"
VERSION="2.0.0"
ARCH="noarch"
PKRELE="1"
# Set the rpmbuild tree; the environment override is for test builds
TOPDIR="${OZO_RPMBUILD_TOPDIR:-/srv/rpmbuild}"
SOURCESDIR="${TOPDIR}/SOURCES"
SPECSDIR="${TOPDIR}/SPECS"
RPMSPATH="${TOPDIR}/RPMS"
SPECFILE="${NAME}.spec"
SPECPATH="${SPECSDIR}/${SPECFILE}"
TARPATH="${SOURCESDIR}/${NAME}-${VERSION}.tar.gz"
# Set the files that go into the source tarball
FILES=("${NAME}" "${NAME}-host.conf.example" "${NAME}.sh" "LICENSE" "README.md" "CHANGELOG.md")

# Work from the directory that holds this script and the files above
cd "$(dirname -- "${0}")"

# Find the Enterprise Linux release and the dist tag of this build host at run time
OSRELE="$(rpm -E '%{?rhel}')"
DIST="$(rpm -E '%{?dist}')"
# Determine if this is not an Enterprise Linux build host
if [[ -z "${OSRELE}" ]]
then
    # Not an Enterprise Linux build host; report and exit
    echo "This is not an Enterprise Linux build host (rpm -E %{rhel} is empty)." >&2
    exit 1
fi
# Set the path of the binary RPM and report what is being built
RPMPATH="${RPMSPATH}/${ARCH}/${NAME}-${VERSION}-${PKRELE}${DIST}.${ARCH}.rpm"
echo "Building ${NAME} ${VERSION}-${PKRELE} for EL${OSRELE} in ${TOPDIR}."

# Iterate over the files to check that every one is present
for FILE in "${FILES[@]}" "${SPECFILE}"
do
    # Determine if the file is missing
    if [[ ! -f "${FILE}" ]]
    then
        # File is missing; report and exit
        echo "Missing ${FILE}; run this script from the root of the source tree." >&2
        exit 1
    fi
done

# Create a private temporary directory, removed on exit
WORKDIR="$(mktemp -d)"
trap 'rm -rf -- "${WORKDIR}"' EXIT
# Create the directory that becomes the top of the tarball
mkdir -- "${WORKDIR}/${NAME}-${VERSION}"

# Copy in file assets
cp -- "${FILES[@]}" "${WORKDIR}/${NAME}-${VERSION}/"

# Create a gzipped tarball in SOURCES (creating SOURCES and SPECS if needed), replacing any old one
mkdir -p -- "${SOURCESDIR}" "${SPECSDIR}"
rm -f -- "${TARPATH}"
tar -czvf "${TARPATH}" -C "${WORKDIR}" "${NAME}-${VERSION}"

# Copy the spec file to SPECS, replacing any old one
rm -f -- "${SPECPATH}"
cp -- "${SPECFILE}" "${SPECPATH}"

# Lint the spec and build the source and binary RPMs; any failure stops the script with a non-zero exit status
rpmlint "${SPECPATH}"
rpmbuild --define "_topdir ${TOPDIR}" -bs "${SPECPATH}"
rpmbuild --define "_topdir ${TOPDIR}" -bb "${SPECPATH}"
# Determine if this is a test build that skips signing
if [[ "${OZO_RPMBUILD_NOSIGN:-0}" == "1" ]]
then
    # Test build; report and do not sign
    echo "OZO_RPMBUILD_NOSIGN=1: not signing ${RPMPATH}"
else
    # Not a test build; sign the RPM
    rpm --addsign "${RPMPATH}"
fi
# Report success
echo "Built ${RPMPATH}."
