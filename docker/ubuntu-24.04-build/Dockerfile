# One image for kernel + release (no per-run apt on macOS amd64 emulation).
# Rebuild: bash scripts/macos-docker-ubuntu-build-image.sh (after Dockerfile edits)
FROM --platform=linux/amd64 ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
ENV DEBCONF_NONINTERACTIVE_SEEN=true
ENV ATV_DOCKER_PREBAKED=1
RUN apt-get update -qq \
	&& apt-get install -y -qq --no-install-recommends \
		apt-utils ca-certificates \
		git make gcc g++ flex bison libssl-dev libelf-dev bc python3 python3-pil \
		patch xz-utils cpio binutils kmod curl ffmpeg timidity freepats \
		clang-18 lld-18 llvm-18 \
		ccache wget curl \
		libicu74 libssl3 openssl \
	&& curl -fsSL -o /tmp/libssl1.1.deb \
		http://security.ubuntu.com/ubuntu/pool/main/o/openssl/libssl1.1_1.1.1f-1ubuntu2.24_amd64.deb \
	&& dpkg -i /tmp/libssl1.1.deb || (apt-get install -f -y -qq --no-install-recommends && dpkg -i /tmp/libssl1.1.deb) \
	&& rm -f /tmp/libssl1.1.deb \
	&& ldconfig \
	&& rm -rf /var/lib/apt/lists/* \
	&& update-alternatives --install /usr/bin/clang clang /usr/bin/clang-18 100 \
	&& update-alternatives --install /usr/bin/ld.lld ld.lld /usr/bin/ld.lld-18 100
WORKDIR /work