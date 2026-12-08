# v2rayN WebAPI Docker image

Docker image for the headless **v2rayN WebAPI** server from
[2dust/v2rayN](https://github.com/2dust/v2rayN), repackaged from the official
signed Linux release. It does not build v2rayN from source: the Dockerfile
downloads the upstream `v2rayN-linux-*-WebAPI.zip` bundle, checks its GPG
signature against the pinned upstream key, and copies the result into a runtime
image.

The image serves the v2rayN REST API plus the bundled proxy cores (xray,
sing-box, mihomo). There is no built-in web UI: the browser front end is a
separate static page that talks to this API. See the upstream guide at
[2dust/v2rayN discussion 10438](https://github.com/2dust/v2rayN/discussions/10438)
for the WebAPI/WebUI setup this image follows.

## Images

The GitHub Actions workflow publishes to:

```text
ghcr.io/dockers-x/v2rayn
docker.io/czyt/v2rayn
```

For upstream release `8.0.3` the workflow publishes these tags:

- `8.0.3`
- `8.0`
- `8`
- `latest`

Supported platforms:

- `linux/amd64`
- `linux/arm64`

`latest` always points at the newest upstream release that ships the WebAPI
bundle. Note that the WebAPI series is published upstream as *prereleases*, so
GitHub's "latest release" still resolves to the last 7.x build without any
WebAPI asset; the workflow therefore scans the release list instead of trusting
`releases/latest`.

## Automatic upstream tracking

`.github/workflows/docker-image.yml` runs on a schedule (every 6 hours) as well
as on manual dispatch. Each run:

1. Finds the newest upstream release that contains all of the required assets
   (`v2rayN-linux-64-WebAPI.zip`, its `.sig`, the arm64 pair, and
   `v2rayN-public-key.asc`).
2. Skips the build entirely if that version is already published.
3. Otherwise builds `linux/amd64` locally, runs the smoke test below, pushes the
   multi-arch image, verifies the published manifests contain both
   architectures, and records the release in `.workflows/last-release.md`.

No manual release step is needed. A new upstream release appears in the registry
within roughly six hours. To pin a specific upstream tag, run the workflow
manually with the `tag` input.

## Verification

Every image is built from a GPG-verified upstream archive and then smoke tested
before it is pushed. The workflow fails, and nothing is published, if any of
these checks break:

- the imported signing key fingerprint differs from the pinned one
  (`76945E9F3E9A168F8070F195805D661C134DFAF68903C199463C31E5AE903AE0`);
- `gpg --verify` does not report `VALIDSIG`;
- `v2rayN.WebAPI.build.json` inside the image does not report the expected
  version;
- the bundled `xray`, `sing-box` or `mihomo` binaries are missing or not
  executable;
- the container starts without `V2RAYN_WEB_API_KEY` (it must refuse);
- `/api/health` does not return `{"status":"ok"}` within 40 seconds;
- `/` does not return 404, or `/api/status` is reachable without a token;
- a wrong key is accepted, or a correct key does not yield a working Bearer
  token.

## Quick start

```sh
openssl rand -hex 32          # generate a management key
cp .env.example .env          # then put the key in .env
docker compose up -d
```

Check that it is alive:

```sh
curl -s http://127.0.0.1:5080/api/health
# {"status":"ok"}
```

Without Compose:

```sh
docker run -d --name v2rayn \
  --restart unless-stopped \
  -e V2RAYN_WEB_API_KEY="$(openssl rand -hex 32)" \
  -p 127.0.0.1:5080:5080 \
  -p 127.0.0.1:10808:10808/tcp \
  -p 127.0.0.1:10808:10808/udp \
  -v v2rayn-data:/data \
  ghcr.io/dockers-x/v2rayn:latest
```

## Using the WebUI

The API enforces a CORS allowlist, so a browser page on another origin is
rejected unless its origin is listed. Set it to wherever your WebUI is served
from — for example the public one at `https://nozilla-x.github.io`:

```sh
V2RAYN_WEB_ALLOWED_ORIGINS=https://nozilla-x.github.io
```

Values must be bare origins: scheme, host, and optional port. No paths, no
trailing slash, no wildcards. Separate multiple origins with commas.

Then open the WebUI, enter the server address (`http://127.0.0.1:5080` when the
browser runs on the same machine) and the management key. The page logs in via
`POST /api/auth/login` and uses the returned Bearer token for everything else.

The API is not the WebUI: opening `http://127.0.0.1:5080/` in a browser returns
404 by design.

## Configuration

| Variable | Default in image | Purpose |
| --- | --- | --- |
| `V2RAYN_WEB_API_KEY` | *(none)* | Management key. Required; the container exits without it. |
| `V2RAYN_WEB_ALLOWED_ORIGINS` | *(none)* | Comma-separated origins allowed by CORS. Set this for any browser UI. |
| `V2RAYN_DATA_HOME` | `/data` | Persistent state: subscriptions, profiles, settings. |
| `ASPNETCORE_URLS` | `http://0.0.0.0:5080` | API listen address. |
| `V2RAYN_WEB_PROXY_PORT` | `10808` | Local proxy port exposed by the cores. |
| `V2RAYN_WEB_PROXY_LISTEN_ALL` | `true` | Listen on all interfaces instead of loopback only. |
| `V2RAYN_WEB_AUTOSTART` | `true` | Start the last active profile on boot. |

The compose file binds published ports to `127.0.0.1`. Change that only if you
really want the API and proxy reachable from the LAN; the API is protected by
the management key, but the proxy port is not authenticated.

## Persistence

All state lives in `/data`, declared as a volume. Back it up with:

```sh
docker run --rm -v v2rayn-data:/data -v "$PWD":/backup alpine \
  tar czf /backup/v2rayn-data.tgz -C /data .
```

The .NET single-file bundle is extracted to `/data/.net-bundle` on first start,
so that directory must be writable by UID `10001`. Named volumes are fine; if
you bind-mount a host directory, `chown 10001:10001` it first.

## Docker Hub publishing

The workflow publishes to GHCR unconditionally. Docker Hub is used only when
both `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN` repository secrets are present;
without them the run logs a note and publishes to GHCR alone.

## Licence

The image packages GPL-3.0 software from 2dust/v2rayN. See [LICENSE](LICENSE).
