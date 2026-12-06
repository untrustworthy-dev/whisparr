ARG BASE_IMAGE=cgr.dev/chainguard/wolfi-base:latest

#=============#
# Build Stage #
#=============#
FROM ${BASE_IMAGE} AS build_whisparr
LABEL stage=build

WORKDIR /build

RUN --mount=type=cache,target=/var/cache,sharing=locked apk upgrade && apk add bash ca-certificates curl jq

SHELL ["/bin/bash", "-c"]

# strip the built-in updater, use container updates
RUN --mount=type=bind,source=.github/dependency-versions.json,target=/build/dv.json \
    --mount=type=bind,source=scripts/fetch-dep.sh,target=/usr/local/bin/fetch-dep <<ENDRUN
set -uex
umask 0022
fetch-dep whisparr whisparr/bin
rm -rf whisparr/bin/Whisparr.Update
branch=$(jq -er '.whisparr.url' dv.json | sed -nE 's#.*/Whisparr\.([a-z]+)\.[0-9.]+(-[a-z]+\.[0-9]+)?\.linux-x64\.tar\.gz$#\1#p')
test -n "${branch}"
printf 'UpdateMethod=docker\nBranch=%s\nPackageAuthor=selfbuilt\n' "${branch}" > whisparr/package_info
ENDRUN

#===============#
# Runtime Stage #
#===============#
FROM ${BASE_IMAGE} AS whisparr
ARG SOURCE_DATE_EPOCH=0

RUN --mount=type=cache,target=/var/cache,sharing=locked \
    --mount=type=bind,from=build_whisparr,source=/build/whisparr,target=/mnt/whisparr \
    --mount=type=bind,source=files,target=/mnt/files <<ENDRUN
set -uex
umask 0022
apk add --no-interactive ca-certificates-bundle curl libcurl-minimal libicu79 libstdc++ openssl-4.0-libssl tzdata
mkdir -p /opt/whisparr
cp -a /mnt/whisparr/. /opt/whisparr
cp -a /mnt/files/. /
find /entry.d -type f -regex '.*\.\(sh\|envsh\)$' -print0 | xargs -r0 chmod +x
chmod +x /entry.sh
mkdir -p /config
chmod 700 /config
chown nonroot:nonroot /config
find / -xdev -exec touch -hd "@${SOURCE_DATE_EPOCH}" {} + || true
ENDRUN

ENV APP_BIN=Whisparr \
    HOME=/config \
    XDG_CONFIG_HOME=/config \
    WHISPARR__SERVER__PORT=6969 \
    WHISPARR__SERVER__URLBASE= \
    WHISPARR__LOG__ANALYTICSENABLED=False
EXPOSE 6969
HEALTHCHECK --interval=30s --timeout=5s --start-period=90s --retries=5 \
  CMD curl -fsS "http://localhost:${WHISPARR__SERVER__PORT}${WHISPARR__SERVER__URLBASE}/ping" || exit 1
VOLUME [ "/config", "/media", "/downloads" ]
USER nonroot
ENTRYPOINT [ "/entry.sh" ]
CMD [ "/opt/whisparr/bin/Whisparr", "-nobrowser", "-data=/config" ]
