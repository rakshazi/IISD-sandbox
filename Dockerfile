FROM fedora:44

ARG HOST_UID=1000
ARG HOST_GID=1000

# arbitrary system deps
ARG DNF_DEPS_SYSTEM="unzip jq git just hugo reuse socat procps-ng"
# go deps
ARG DNF_DEPS_GO="golang gopls libolm libolm-devel"
# python, ansible deps
ARG DNF_DEPS_PYTHON="python3 python3-devel python3-pillow python3-numpy python3-scipy python3-pip python3-lsp-server ansible-core ansible-lint ansible"
# node deps
ARG DNF_DEPS_NODE="nodejs24 typescript yarnpkg"
# security deps: scanners, secret detection, structural search, etc.
ARG DNF_DEPS_SECURITY="gosec staticcheck govulncheck gitleaks trivy grype hadolint ShellCheck ripgrep bubblewrap openssl openssh-clients openssh-server"
# pdf toolchain
ARG DNF_DEPS_PDF="pandoc-cli poppler-utils rsms-inter-fonts redhat-display-fonts liberation-sans-fonts"
# all deps to install. If you don't need something, just remove it from the list
ENV DNF_DEPS="$DNF_DEPS_SYSTEM $DNF_DEPS_GO $DNF_DEPS_PYTHON $DNF_DEPS_NODE $DNF_DEPS_SECURITY $DNF_DEPS_PDF"

ENV HOME=/home/agent
ENV GOPATH=$HOME/go
ENV GOCACHE=/tmp
ENV PATH=$GOPATH/bin:$HOME/.local/bin:$PATH
ENV U2NET_HOME=/opt/rembg/cache

# Security databases live on the host mount ~/.omp/cache, not in the image.
# Refresh them with the commands in README.md while the sandbox has network access.
ENV TRIVY_CACHE_DIR=/home/agent/.pi/cache/trivy
ENV GRYPE_DB_CACHE_DIR=/home/agent/.pi/cache/grype
ENV GOVULNDB=/home/agent/.pi/cache/govulndb
ENV TRIVY_SKIP_DB_UPDATE=true
ENV TRIVY_SKIP_JAVA_DB_UPDATE=true
ENV GRYPE_DB_AUTO_UPDATE=false
ENV GRYPE_DB_VALIDATE_AGE=false

COPY ./xdg-open.sh $HOME/.local/bin/xdg-open

RUN (getent group "${HOST_GID}" >/dev/null || groupadd -g "${HOST_GID}" agent) && \
	(getent passwd "${HOST_UID}" >/dev/null || useradd -u "${HOST_UID}" -g "${HOST_GID}" -s /bin/bash -M -d "$HOME" agent) && \
	getent passwd "${HOST_UID}" >/dev/null && \
	mkdir -p $HOME/workspace && \
	mkdir -p $HOME/.local/bin && \
	mkdir -p "$GOPATH/src" "$GOPATH/bin" && chmod -R 777 "$GOPATH" && \
	chmod +x $HOME/.local/bin/xdg-open

RUN echo "Installing system packages..." && \
	dnf install -yq $DNF_DEPS && \
	echo "Cleaning up..." && \
	dnf clean all -q && \
	echo "[agent] Installing pi..." && \
	npm install -g --ignore-scripts @earendil-works/pi-coding-agent && \
	echo "[go] Installing mockery..." && \
	go install github.com/vektra/mockery/v3@latest && \
	echo "[go] Installing swag..." && \
	go install github.com/swaggo/swag/cmd/swag@latest && \
	echo "[security] Installing actionlint..." && \
	go install github.com/rhysd/actionlint/cmd/actionlint@latest && \
	echo "[go] Installing golangci-lint..." && \
	GOLANGCI_LINT_URL=$(curl -fsSL --connect-timeout 10 https://api.github.com/repos/golangci/golangci-lint/releases/latest | jq -r '.assets[] | select(.name | endswith("-linux-amd64.tar.gz")) | .browser_download_url') && \
	GOLANGCI_LINT_TMP=$(mktemp -d) && \
	curl -fsSL --connect-timeout 10 "$GOLANGCI_LINT_URL" | tar -xz -C "$GOLANGCI_LINT_TMP" --strip-components=1 && \
	mv "$GOLANGCI_LINT_TMP/golangci-lint" $HOME/.local/bin/golangci-lint && \
	chmod +x $HOME/.local/bin/golangci-lint && \
	rm -rf "$GOLANGCI_LINT_TMP" && \
	echo "[pdf] Installing typst (not packaged in Fedora)..." && \
	curl -fsSL --connect-timeout 10 https://github.com/typst/typst/releases/latest/download/typst-x86_64-unknown-linux-musl.tar.xz | tar -xJ -C $HOME/.local/bin --strip-components=1 typst-x86_64-unknown-linux-musl/typst && \
	mv $GOPATH/bin/swag $HOME/.local/bin/swag && \
	mv $GOPATH/bin/mockery $HOME/.local/bin/mockery && \
	mv $GOPATH/bin/actionlint $HOME/.local/bin/actionlint && \
	printf '%s\n' '#!/bin/sh' 'set -eu' 'if [ ! -d "${GOVULNDB:-}" ]; then' '  echo "Go vulnerability database missing at ${GOVULNDB:-<unset>}; run the README security DB update command." >&2' '  exit 2' 'fi' 'exec /usr/bin/govulncheck -db "file://${GOVULNDB}" "$@"' > $HOME/.local/bin/govulncheck && \
	chmod +x $HOME/.local/bin/govulncheck && \
	chown -R "${HOST_UID}:${HOST_GID}" $HOME

# rembg to work with images
RUN echo "[images] installing rembg and pulling model..." && \
	python3 -m venv /opt/rembg/venv && \
	/opt/rembg/venv/bin/pip install --no-cache-dir --disable-pip-version-check "rembg[cpu]==2.0.88" && \
	/opt/rembg/venv/bin/python -c "from rembg import new_session; new_session('isnet-anime')" && \
	chmod -R a+rX /opt/rembg

WORKDIR /home/agent/workspace
USER ${HOST_UID}:${HOST_GID}
