# Build stage: Godot headless web export
# Requires dist/Godot_linux.zip and dist/templates.tpz in the build context
# (downloaded from https://github.com/godotengine/godot/releases/tag/4.7-stable).
# In-container downloads of these assets 404 on the docker VM, so they are fetched
# on the host first.
FROM debian:stable-slim AS export

ARG GODOT_VERSION=4.7-stable

RUN apt-get update \
 && apt-get install -y --no-install-recommends unzip \
 && rm -rf /var/lib/apt/lists/*

COPY dist/Godot_linux.zip /tmp/godot.zip
COPY dist/templates.tpz /tmp/templates.tpz

RUN unzip -o /tmp/godot.zip -d /tmp/godot-bin \
 && mv /tmp/godot-bin/Godot_v${GODOT_VERSION}_linux.x86_64 /usr/local/bin/godot \
 && chmod +x /usr/local/bin/godot \
 && mkdir -p /tmp/tpl /root/.local/share/godot/export_templates \
 && unzip -o /tmp/templates.tpz -d /tmp/tpl \
 && mv /tmp/tpl/templates /root/.local/share/godot/export_templates/4.7.stable

WORKDIR /src
COPY . /src

RUN godot --headless --path /src --import \
 && mkdir -p /out \
 && godot --headless --path /src --export-release "Web" /out/index.html

# Serve stage: Caddy with cross-origin isolation headers (needed for WASM threads)
FROM caddy:2-alpine

COPY deploy/Caddyfile /etc/caddy/Caddyfile
COPY --from=export /out/ /srv
