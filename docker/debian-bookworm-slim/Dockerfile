# Quiet one-shot Debian for extract-vmlinux / strings (no debconf spam per apt install).
# Build: bash scripts/macos-docker-debian-build-image.sh
FROM --platform=linux/amd64 debian:bookworm-slim
ENV DEBIAN_FRONTEND=noninteractive
ENV DEBCONF_NONINTERACTIVE_SEEN=true
RUN apt-get update -qq \
	&& apt-get install -y -qq --no-install-recommends apt-utils \
	&& apt-get install -y -qq --no-install-recommends ca-certificates binutils python3 \
	&& rm -rf /var/lib/apt/lists/*