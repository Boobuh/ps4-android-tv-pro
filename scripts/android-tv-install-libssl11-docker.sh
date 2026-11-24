#!/usr/bin/env bash
# OpenOrbis PkgTool.Core is a .NET single-file host that loads OpenSSL 1.1 for pkg_build/pkg_validate.
# Ubuntu 24.04+ only ships libssl3 — without libssl1.1 you get: "No usable version of libssl was found".
# Safe to call repeatedly (no-op when libssl.so.1.1 is already present).
set -euo pipefail

if ldconfig -p 2>/dev/null | grep -q 'libssl.so.1.1'; then
  exit 0
fi

export DEBIAN_FRONTEND=noninteractive
URL="${ATV_LIBSSL11_DEB:-http://security.ubuntu.com/ubuntu/pool/main/o/openssl/libssl1.1_1.1.1f-1ubuntu2.24_amd64.deb}"

if ! command -v wget >/dev/null 2>&1; then
  # shellcheck source=lib/docker-incontainer-bootstrap.sh
  source /work/scripts/lib/docker-incontainer-bootstrap.sh
  docker_apt_install wget ca-certificates
fi

tmpdir="${TMPDIR:-/tmp}"
deb="${tmpdir}/libssl1.1_${ATV_LIBSSL11_ARCH:-amd64}.deb"
wget -q "$URL" -O "$deb"
dpkg -i "$deb" || apt-get install -f -y -qq
rm -f "$deb"
ldconfig