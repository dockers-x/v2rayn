ARG DOTNET_RUNTIME_VERSION=10.0

# Stage 1: download the official WebAPI bundle, verify the upstream GPG
# signature, and unpack it. Nothing from this stage runs at runtime.
FROM --platform=$BUILDPLATFORM ubuntu:24.04 AS downloader

ARG TARGETARCH
ARG UPSTREAM_REPO=2dust/v2rayN
ARG V2RAYN_VERSION
ARG V2RAYN_GPG_KEY=76945E9F3E9A168F8070F195805D661C134DFAF68903C199463C31E5AE903AE0

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl gnupg unzip \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /tmp/v2rayn

RUN set -eux; \
    : "${V2RAYN_VERSION:?V2RAYN_VERSION build arg is required, for example 8.0.3}"; \
    case "${TARGETARCH}" in \
      amd64) release_arch=64 ;; \
      arm64) release_arch=arm64 ;; \
      *) echo "Unsupported Docker target architecture: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    archive="v2rayN-linux-${release_arch}-WebAPI.zip"; \
    base_url="https://github.com/${UPSTREAM_REPO}/releases/download/${V2RAYN_VERSION}"; \
    curl -fsSL --retry 5 --retry-all-errors --connect-timeout 30 \
      -o "${archive}" "${base_url}/${archive}"; \
    curl -fsSL --retry 5 --retry-all-errors --connect-timeout 30 \
      -o "${archive}.sig" "${base_url}/${archive}.sig"; \
    curl -fsSL --retry 5 --retry-all-errors --connect-timeout 30 \
      -o v2rayN-public-key.asc "${base_url}/v2rayN-public-key.asc"; \
    export GNUPGHOME="$(mktemp -d)"; \
    gpg --batch --quiet --import v2rayN-public-key.asc; \
    actual_key="$(gpg --batch --with-colons --fingerprint 2>/dev/null | awk -F: '/^fpr:/{print $10; exit}')"; \
    test "${actual_key}" = "${V2RAYN_GPG_KEY}"; \
    gpg --batch --status-fd 1 --verify "${archive}.sig" "${archive}" \
      | grep -q '^\[GNUPG:\] VALIDSIG '; \
    mkdir -p /out; \
    unzip -q "${archive}" -d /out; \
    test -f /out/v2rayN.WebAPI; \
    test -f /out/v2rayN.WebAPI.build.json; \
    test -f /out/bin/xray/xray; \
    test -f /out/bin/sing_box/sing-box; \
    test -f /out/bin/mihomo/mihomo; \
    test -f /out/bin/geoip.dat; \
    test -f /out/bin/geosite.dat; \
    grep -q "\"version\":\"${V2RAYN_VERSION}\"" /out/v2rayN.WebAPI.build.json; \
    rm -f /out/.env.example

# Stage 2: runtime. runtime-deps ships the glibc 2.39 and ICU libraries the
# single-file .NET 10 binary needs; a bare debian/ubuntu image is not enough.
FROM mcr.microsoft.com/dotnet/runtime-deps:${DOTNET_RUNTIME_VERSION}

ARG V2RAYN_VERSION
ARG BUILD_TIME
ARG GIT_COMMIT

LABEL org.opencontainers.image.title="v2rayN WebAPI" \
      org.opencontainers.image.description="Headless v2rayN WebAPI server, repackaged from the official signed upstream release" \
      org.opencontainers.image.version="${V2RAYN_VERSION}" \
      org.opencontainers.image.created="${BUILD_TIME}" \
      org.opencontainers.image.revision="${GIT_COMMIT}" \
      org.opencontainers.image.source="https://github.com/2dust/v2rayN" \
      org.opencontainers.image.url="https://github.com/2dust/v2rayN/discussions/10438" \
      org.opencontainers.image.licenses="GPL-3.0"

COPY healthcheck.sh /usr/local/bin/v2rayn-healthcheck
RUN chmod 0755 /usr/local/bin/v2rayn-healthcheck
COPY --from=downloader --chown=10001:10001 /out/ /app/

ENV ASPNETCORE_URLS=http://0.0.0.0:5080 \
    V2RAYN_DATA_HOME=/data \
    V2RAYN_WEB_PROXY_PORT=10808 \
    V2RAYN_WEB_PROXY_LISTEN_ALL=true \
    V2RAYN_WEB_AUTOSTART=true \
    DOTNET_BUNDLE_EXTRACT_BASE_DIR=/data/.net-bundle \
    DOTNET_RUNNING_IN_CONTAINER=true

# /data must be writable by the runtime user: the single-file bundle extracts
# itself into /data/.net-bundle on first start. Named volumes inherit this
# ownership; bind mounts need an explicit chown on the host.
RUN mkdir -p /data && chown 10001:10001 /data

WORKDIR /app
USER 10001:10001

EXPOSE 5080/tcp 10808/tcp 10808/udp
VOLUME ["/data"]

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD ["/usr/local/bin/v2rayn-healthcheck"]

ENTRYPOINT ["/app/v2rayN.WebAPI", "--foreground"]
