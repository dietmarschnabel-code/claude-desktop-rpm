#!/usr/bin/env bash
# Build the claude-desktop-rpm RPMs (main package, -service subpackage, source RPM).
# Requires: rpm-build, systemd-rpm-macros, tar, gzip.   Output: build/rpmbuild/{RPMS,SRPMS}
set -euo pipefail
cd "$(dirname "$0")/.."

NAME=claude-desktop-rpm
VERSION="$(awk '/^Version:/{print $2; exit}' packaging/claude-desktop-rpm.spec)"
TOP="$PWD/build/rpmbuild"

rm -rf "$TOP"
mkdir -p "$TOP"/{SOURCES,BUILD,RPMS,SRPMS}

tar --exclude-vcs --exclude=./build --exclude=./rpm-out --exclude='*.rpm' --exclude='*.deb' \
    --transform "s,^\.,${NAME}-${VERSION}," \
    -czf "$TOP/SOURCES/${NAME}-${VERSION}.tar.gz" .

rpmbuild -ba --define "_topdir $TOP" packaging/claude-desktop-rpm.spec
echo
find "$TOP/RPMS" "$TOP/SRPMS" -name '*.rpm' -print
