ARG JAVA_VERSION=17
# Where the server comes from: "modpack" (the .zip next to this file) or "paper"
ARG SERVER_TYPE=modpack

FROM alpine:3.20 AS modpack

RUN apk add --no-cache unzip
COPY --chmod=755 scripts/extract-modpack.sh /usr/local/bin/
COPY *.zip /tmp/pack/

RUN extract-modpack.sh /tmp/pack /server

FROM alpine:3.20 AS paper

ARG JAVA_VERSION
ARG PAPER_VERSION=1.21.11
ARG PAPER_BUILD=latest

RUN apk add --no-cache curl jq
COPY --chmod=755 scripts/download-paper.sh /usr/local/bin/

RUN download-paper.sh "${PAPER_VERSION}" "${PAPER_BUILD}" "${JAVA_VERSION}" /server

# Plugin jars from the "plugins" build context (paper/plugins), loaded with
# --add-plugin-dir; their data still goes to plugins/ in the data volume
COPY --from=plugins . /server/bundled-plugins/
RUN find /server/bundled-plugins -type f ! -name '*.jar' -delete

# Only the selected source stage is built
FROM ${SERVER_TYPE} AS builder

# ── Runtime ──
FROM eclipse-temurin:${JAVA_VERSION}-jre

ARG SERVER_TYPE

RUN install -d -o ubuntu -g ubuntu /data

COPY --from=builder --chown=ubuntu:ubuntu /server /opt/minecraft/server
COPY --chmod=755 entrypoint.sh scripts/run-as-user.sh scripts/link-data.sh scripts/build-properties.sh /usr/local/bin/

ENV SERVER_DIR=/opt/minecraft/server \
    DATA_DIR=/data \
    SERVER_TYPE=${SERVER_TYPE}

WORKDIR /opt/minecraft/server

VOLUME /data
EXPOSE 25565

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
