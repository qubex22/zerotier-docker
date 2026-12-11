# zerotier-docker

Container image of [ZeroTier One](https://github.com/zerotier/ZeroTierOne), built
from the official upstream source tag by **GitHub Actions**, published to **GHCR**,
and announced as a **GitHub Release** for every new upstream version.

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
workflow).

## Automation

[`.github/workflows/build.yml`](.github/workflows/build.yml), on a daily schedule,
on every push to `main`, and on manual dispatch:

1. **resolve** — latest stable upstream tag via the GitHub API; checks whether the
   image (`:<version>`) and the release (`v<version>`) already exist.
2. **build** — if the image is missing: compiles ZeroTier One from the tagged
   source (incl. the Rust `zeroidc` component) and pushes `<version>` + `latest`
   to GHCR.
3. **release** — if the release is missing: creates GitHub Release `v<version>`
   with the image digest, pull instructions and the upstream release notes.
   This also backfills releases for images built before this job existed.

Both steps are idempotent: re-runs, duplicate schedules and unrelated pushes are
cheap no-ops.

**Manual builds:** Actions → build → *Run workflow* — optional `version`
(e.g. `1.16.2`) and `force` to rebuild an existing tag.

## Deploy (VyOS router)

The package is public; podman pulls it anonymously:

```
set container name zt1 image 'ghcr.io/qubex22/zerotier-docker:1.16.2'
commit
save
```

The `vyos-container-zt1` unit recreates the container from the new image; the
node identity persists in the existing `ZT_Path` volume
(`/config/containers/zt1`).

Rollback: point the image back at the previous tag (or the official
`zerotier/zerotier:latest`) and commit again.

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
- The final image is ~139 MB; the build takes a few minutes per upstream release.
