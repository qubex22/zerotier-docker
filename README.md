# zerotier-docker

Container image of [ZeroTier One](https://github.com/zerotier/ZeroTierOne), built
from the official upstream source tag — automatically via GitHub Actions
(→ GHCR), with a local-build fallback for the home lab.

## Why this exists

The prebuilt `docker.io/zerotier/zerotier` image stopped at **1.14.2** (Nov 2024),
even though upstream has released 1.16.x since. Publishing that image is a **manual,
unautomated release step** — the maintainer's own words on
[issue #2401](https://github.com/zerotier/ZeroTierOne/issues/2401) were *"Whoops.
Forgot to push that out"* — and the request to fix it
([issue #2530](https://github.com/zerotier/ZeroTierOne/issues/2530)) has sat open and
unanswered since Oct 2025. The in-repo `zerotier-containerized` Dockerfile is also
stale (1.8.6 on Debian buster, EOL).

This repository builds the requested upstream **release source tag** on a current
Debian base.

## Image

```
ghcr.io/qubex22/zerotier-docker:<version>    # e.g. 1.16.2
ghcr.io/qubex22/zerotier-docker:latest       # most recently built version
```

Platform: `linux/amd64` (arm64 can be enabled by adding it to `PLATFORMS` in the
workflow; it builds under QEMU and is slow).

## Automatic builds (GitHub Actions)

[`.github/workflows/build.yml`](.github/workflows/build.yml):

1. Runs **daily**, on every push to `main`, and on manual dispatch.
2. Resolves the latest stable upstream release tag via the GitHub API.
3. Skips the build if `ghcr.io/qubex22/zerotier-docker:<version>` already exists.
4. Otherwise builds (`--build-arg ZT_VERSION=<version>`) and pushes `<version>`
   and `latest` to GHCR.

Manual build of a specific version: **Actions → build → Run workflow**, set
`version` (e.g. `1.16.2`) and optionally `force` to rebuild an existing tag.

## Local build (fallback, e.g. Unraid)

```sh
./build.sh                # latest upstream stable release
./build.sh 1.16.2         # specific version
FORCE=1 ./build.sh        # rebuild even if the tag exists
```

- Idempotent: exits quickly if `zerotier-docker:<version>` already exists.
- Compiles ZeroTier One from the release tarball (incl. the Rust-based `zeroidc`
  component for SSO support) and produces `zerotier-docker:<version>` + `:latest`.
- Smoke test: starts a throwaway container and verifies `zerotier-cli info`
  reports the expected version. Log: `build.log`.
- Verified: builds 1.16.2 from source, daemon reports `200 info <addr> 1.16.2`.

## Deploy to the VyOS router (zt1)

Either point the container at GHCR (public package, no auth needed):

```
set container name zt1 image 'ghcr.io/qubex22/zerotier-docker:1.16.2'
```

or ship a locally built image over SSH with automatic rollback:

```sh
./deploy.sh 1.16.2
```

`deploy.sh` streams the image to the router (`docker save | ssh vyos podman
load`), retags it as `localhost/zerotier-docker:stable`, restarts the VyOS
container unit and verifies the reported version — rolling back to the previous
image if the new one doesn't come up.

The container's identity persists in the existing `ZT_Path` volume
(`/config/containers/zt1`). Rollback manually: retag the previous version as
`stable` (or set the config image back) and restart the unit.

## Usage (generic docker)

Requires `NET_ADMIN` and `/dev/net/tun`. Persist `/var/lib/zerotier-one` to keep
the node identity across upgrades.

```sh
docker run -d \
  --name zerotier \
  --network host \
  --cap-add NET_ADMIN \
  --device /dev/net/tun \
  -v zerotier-data:/var/lib/zerotier-one \
  ghcr.io/qubex22/zerotier-docker:1.16.2

docker exec zerotier zerotier-cli join <network-id>
```

## Notes

- The image bundles ZeroTier One, licensed under the
  [Business Source License 1.1](https://github.com/zerotier/ZeroTierOne/blob/dev/LICENSE.txt).
  This repository only contains build automation.
- Build-time dependencies: `build-essential`, a Rust toolchain (installed via
  rustup in the builder stage); the final image is ~139 MB.
