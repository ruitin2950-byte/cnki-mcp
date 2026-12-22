ARG CNKI_COMMIT=f7f423c9962c2cfcde8b31086bdb3e1099c46888

FROM golang:1.26-bookworm AS cnki-builder
ARG CNKI_COMMIT
RUN mkdir -p /out \
 && GOBIN=/out go install github.com/ExquisiteCore/cnki-search/cmd/cnki@${CNKI_COMMIT}

FROM python:3.12-slim

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates gosu \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY pyproject.toml README.md LICENSE THIRD_PARTY_NOTICES.md ./
COPY cnki_chatgpt ./cnki_chatgpt

RUN pip install --no-cache-dir .

COPY --from=cnki-builder /out/cnki /usr/local/bin/cnki

RUN useradd --create-home --uid 10001 appuser

ENV CNKI_BIN=/usr/local/bin/cnki \
    HOST=0.0.0.0 \
    PORT=8000 \
    PYTHONUNBUFFERED=1 \
    CNKI_RECSYS_IP=121.194.4.237

# Runtime DNS override and diagnostics
RUN printf '%s\n' \
    '#!/bin/sh' \
    'set -e' \
    'echo "[CNKI] Configured IP: ${CNKI_RECSYS_IP:-UNSET}"' \
    'echo "[CNKI] Hosts before modification:"' \
    'cat /etc/hosts' \
    'if [ -n "$CNKI_RECSYS_IP" ]; then' \
    '  awk "!/recsys[.]cnki[.]net/" /etc/hosts > /tmp/cnki-hosts' \
    '  printf "%s recsys.cnki.net\n" "$CNKI_RECSYS_IP" >> /tmp/cnki-hosts' \
    '  cat /tmp/cnki-hosts > /etc/hosts' \
    'fi' \
    'echo "[CNKI] Hosts after modification:"' \
    'cat /etc/hosts' \
    'echo "[CNKI] Runtime DNS:"' \
    'getent ahostsv4 recsys.cnki.net || true' \
    'echo "[CNKI] DNS as appuser:"' \
    'gosu appuser python -c "import socket; print(socket.getaddrinfo(\"recsys.cnki.net\",443))" || true' \
    'echo "[CNKI] HTTPS as appuser:"' \
    'gosu appuser python -c "import urllib.request,json; r=urllib.request.urlopen(\"https://recsys.cnki.net/RCDService/api/UtilityOpenApi/GenerateClientID\",timeout=15); print(\"HTTP\",r.status,\"Success:\",json.load(r).get(\"Success\"))" || true' \
    'exec gosu appuser "$@"' \
    > /usr/local/bin/start-cnki.sh \
 && chmod 755 /usr/local/bin/start-cnki.sh
