# Dockerfile for netprobe
# https://github.com/plaintextpackets/netprobe_lite/

# Speed test tools, built from source with the current Go release, so their Go standard
# library and golang.org/x/net carry the latest security fixes (the release binaries lag behind)
FROM golang:alpine AS speedtools
RUN apk add --no-cache git
ARG LIBRESPEED_CLI_VERSION=v1.0.15
ARG SPEEDTEST_GO_VERSION=v1.8.3
ENV CGO_ENABLED=0
RUN git clone --quiet --depth 1 --branch ${LIBRESPEED_CLI_VERSION} https://github.com/librespeed/speedtest-cli /src/librespeed-cli && \
    cd /src/librespeed-cli && \
    go get golang.org/x/net@latest && go mod tidy && \
    go build -trimpath -o /out/librespeed-cli \
        -ldflags "-s -w -X 'github.com/librespeed/speedtest-cli/defs.ProgName=librespeed-cli' -X 'github.com/librespeed/speedtest-cli/defs.ProgVersion=${LIBRESPEED_CLI_VERSION}' -X 'github.com/librespeed/speedtest-cli/defs.BuildDate=$(date -u '+%Y-%m-%d %H:%M:%S %Z')'" \
        main.go
RUN GOBIN=/out go install -trimpath -ldflags "-s -w" github.com/showwin/speedtest-go@${SPEEDTEST_GO_VERSION}

FROM python:3.13-alpine

ENV PYTHONUNBUFFERED=1 \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_NO_DEV=1 \
    UV_PYTHON_DOWNLOADS=never \
    PATH="/netprobe_lite/.venv/bin:$PATH"

# Security updates published since the base image was built,
# iputils for a ping with jitter data in the output.
# The system pip (with vendored packages) is unused, the app runs from /netprobe_lite/.venv
RUN apk upgrade --no-cache && apk add --no-cache iputils && python -m pip uninstall -y pip

COPY --from=speedtools /out/librespeed-cli /out/speedtest-go /usr/local/bin/

WORKDIR /netprobe_lite

# Dependencies (without the dev group); uv is only mounted for this step and is not part of the image
COPY pyproject.toml uv.lock ./
RUN --mount=from=ghcr.io/astral-sh/uv:latest,source=/uv,target=/bin/uv \
    --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --no-install-project

COPY src .

# Run the venv's python directly: "uv run" would sync the environment (incl. dev dependencies) at every start
ENTRYPOINT [ "python", "main.py" ]
