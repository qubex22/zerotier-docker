# syntax=docker/dockerfile:1
#
# Containerized ZeroTier One built from the official upstream source tag.
#
# Why this exists: the prebuilt docker.io/zerotier/zerotier image stopped at
# 1.14.2 (Nov 2024) because publishing it is a manual, unautomated release step
# (upstream issue zerotier/ZeroTierOne#2530), and the in-repo
# "zerotier-containerized" Dockerfile is frozen at 1.8.6 on Debian buster.
# This image compiles the requested upstream release tag on a current base.
#
# Build locally (Unraid): ./build.sh [version]
# Manual:  docker build --build-arg ZT_VERSION=1.16.2 -t zerotier-docker .
#
# Run: needs NET_ADMIN capability and /dev/net/tun (see README.md).

ARG ZT_VERSION=1.16.2

FROM debian:bookworm-slim AS builder
ARG ZT_VERSION
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    PATH=/usr/local/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        build-essential ca-certificates curl pkg-config libssl-dev \
 && rm -rf /var/lib/apt/lists/*
# make one also builds zeroidc (SSO) from rustybits, which needs a Rust toolchain
RUN curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs \
      | sh -s -- -y --profile minimal --default-toolchain stable --no-modify-path \
 && rustc --version && cargo --version
WORKDIR /src
RUN curl -fsSL --retry 5 --retry-delay 2 -o /tmp/zt.tar.gz \
      "https://github.com/zerotier/ZeroTierOne/archive/refs/tags/${ZT_VERSION}.tar.gz" \
 && tar -xzf /tmp/zt.tar.gz --strip-components=1 \
 && rm -f /tmp/zt.tar.gz \
 && make -j"$(nproc)" ZT_OFFICIAL=1 one

FROM debian:bookworm-slim
ARG ZT_VERSION
LABEL org.opencontainers.image.title="zerotier-docker" \
      org.opencontainers.image.description="ZeroTier One ${ZT_VERSION}, built from upstream source" \
      org.opencontainers.image.version="${ZT_VERSION}" \
      org.opencontainers.image.source="https://github.com/zerotier/ZeroTierOne"
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates libatomic1 libssl3 \
 && rm -rf /var/lib/apt/lists/*
COPY --from=builder /src/zerotier-one    /usr/sbin/zerotier-one
COPY --from=builder /src/zerotier-cli    /usr/sbin/zerotier-cli
COPY --from=builder /src/zerotier-idtool /usr/sbin/zerotier-idtool
COPY main.sh /main.sh
RUN chmod 0755 /main.sh && mkdir -p /var/lib/zerotier-one

# ZeroTier relies on UDP port 9993
EXPOSE 9993/udp
VOLUME ["/var/lib/zerotier-one"]

ENTRYPOINT ["/main.sh"]
CMD ["zerotier-one"]
