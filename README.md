# zerotier-docker

Container image of [ZeroTier One](https://github.com/zerotier/ZeroTierOne), built
from the official upstream source tag with your own Docker engine — no GitHub
Actions, no prebuilt-image dependency.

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
Debian base, using the local docker engine (originally built on Unraid).

## Build

```sh
./build.sh                # latest upstream stable release
./build.sh 1.16.2         # specific version
FORCE=1 ./build.sh        # rebuild even if the tag exists
```

- Idempotent: exits quickly if `zerotier-docker:<version>` already exists.
- The build compiles ZeroTier One from the release tarball (incl. the Rust-based
  `zeroidc` component for SSO support) and produces `zerotier-docker:<version>`
  and `:latest`.
- After building it starts a throwaway container and verifies
  `zerotier-cli info` reports the expected version (smoke test).
- Log: `build.log` in the repo directory.

Verified: builds 1.16.2 from source, daemon reports `200 info <addr> 1.16.2`.

### Scheduling (optional)

Nothing is scheduled by default. On Unraid, add `build.sh` as a
[User Scripts](https://forums.unraid.net/topic/97319-plugins-user-scripts/) entry
and give it a daily or weekly schedule; the idempotency check makes it a no-op
between upstream releases.

## Deploy to the VyOS router (zt1)

```sh
./deploy.sh 1.16.2
```

`deploy.sh` streams the image to the router over SSH (`docker save | ssh vyos
podman load`), retags it as `localhost/zerotier-docker:stable`, restarts the
VyOS container unit and verifies the reported version — with **automatic
rollback** to the previous image if the new one doesn't come up.

One-time VyOS setup (config mode, then `commit` + `save`):

```
set container name zt1 image 'localhost/zerotier-docker:stable'
```

The VyOS `vyos-container-zt1` unit keeps running as before; the container's
identity persists in the existing `ZT_Path` volume (`/config/containers/zt1`).
Rollback manually: retag `localhost/zerotier-docker:stable` to the previous
version and restart the unit — versioned tags stay on the router.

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
  zerotier-docker:1.16.2

docker exec zerotier zerotier-cli join <network-id>
```

## Notes

- The image bundles ZeroTier One, licensed under the
  [Business Source License 1.1](https://github.com/zerotier/ZeroTierOne/blob/dev/LICENSE.txt).
  This repository only contains build automation.
- Build-time dependencies: `build-essential`, a Rust toolchain (installed via
  rustup in the builder stage) and ~2 GB of build cache — the final image is
  ~139 MB.
