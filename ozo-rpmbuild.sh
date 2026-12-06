#!/bin/bash
# Script Name: ozo-rpmbuild.sh
# Version    : 1.0.1
# Description: Packs the source tarball, lints the spec, and builds and signs the ozo-znap-and-zhip RPM on an Enterprise Linux build host. Run it from the root of the source tree, which may be a git checkout or an extracted release tarball: bash ozo-rpmbuild.sh
# Author     : Andy Lievertz <alievertz@onezeroone.dev>
# Copyright  : Copyright (C) 2023-2026 Andy Lievertz
# License    : GNU General Public License, version 2 only (GPL-2.0-only). This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License version 2 as published by the Free Software Foundation. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the LICENSE file or https://www.gnu.org/licenses/old-licenses/gpl-2.0.html for details.
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

# Set variables
NAME="ozo-znap-and-zhip"
VERSION="1.0.1"
ARCH="noarch"
PKRELE="1"
# The rpmbuild tree; the environment override is for testing
TOPDIR="${OZO_RPMBUILD_TOPDIR:-/srv/rpmbuild}"
SOURCESDIR="${TOPDIR}/SOURCES"
SPECSDIR="${TOPDIR}/SPECS"
RPMSPATH="${TOPDIR}/RPMS"
SPECFILE="${NAME}.spec"
SPECPATH="${SPECSDIR}/${SPECFILE}"
TARPATH="${SOURCESDIR}/${NAME}-${VERSION}.tar.gz"
# The files that go into the source tarball
FILES=("${NAME}" "${NAME}-host.conf.example" "${NAME}.sh" "LICENSE" "README.md" "CHANGELOG.md")

# Work from the directory that holds this script and the files above
cd "$(dirname -- "${0}")"

# Determine the Enterprise Linux release and the dist tag of this build host at run time
OSRELE="$(rpm -E '%{?rhel}')"
DIST="$(rpm -E '%{?dist}')"
if [[ -z "${OSRELE}" ]]
then
    echo "This is not an Enterprise Linux build host (rpm -E %{rhel} is empty)." >&2
    exit 1
fi
RPMPATH="${RPMSPATH}/${ARCH}/${NAME}-${VERSION}-${PKRELE}${DIST}.${ARCH}.rpm"
echo "Building ${NAME} ${VERSION}-${PKRELE} for EL${OSRELE} in ${TOPDIR}."

# Check that every file is present
for FILE in "${FILES[@]}" "${SPECFILE}"
do
    if [[ ! -f "${FILE}" ]]
    then
        echo "Missing ${FILE}; run this script from the root of the source tree." >&2
        exit 1
    fi
done

# Create a private temporary directory, removed on exit
WORKDIR="$(mktemp -d)"
trap 'rm -rf -- "${WORKDIR}"' EXIT
mkdir -- "${WORKDIR}/${NAME}-${VERSION}"

# Copy in file assets
cp -- "${FILES[@]}" "${WORKDIR}/${NAME}-${VERSION}/"

# Create a gzipped tarball in SOURCES, replacing any old one
rm -f -- "${TARPATH}"
tar -czvf "${TARPATH}" -C "${WORKDIR}" "${NAME}-${VERSION}"

# Copy the spec file to SPECS, replacing any old one
rm -f -- "${SPECPATH}"
cp -- "${SPECFILE}" "${SPECPATH}"

# Lint the spec, build the source and binary RPMs, and sign the binary RPM; any failure stops the script with a non-zero exit status
rpmlint "${SPECPATH}"
rpmbuild --define "_topdir ${TOPDIR}" -bs "${SPECPATH}"
rpmbuild --define "_topdir ${TOPDIR}" -bb "${SPECPATH}"
rpm --addsign "${RPMPATH}"
echo "Built and signed ${RPMPATH}."
