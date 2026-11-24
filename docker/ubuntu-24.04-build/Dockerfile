# Android TV / kernel build runners: apt-utils preinstalled so apt never prints
# "debconf: delaying package configuration, since apt-utils is not installed".
FROM --platform=linux/amd64 ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
ENV DEBCONF_NONINTERACTIVE_SEEN=true
RUN apt-get update -qq \
	&& apt-get install -y -qq --no-install-recommends apt-utils ca-certificates 2>/dev/null \
	&& rm -rf /var/lib/apt/lists/*