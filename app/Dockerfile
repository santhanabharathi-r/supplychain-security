# syntax=docker/dockerfile:1

# Base images are pinned by digest so builds are repeatable and a moved tag
# cannot silently change what we ship. Dependabot (docker ecosystem) opens PRs
# to refresh these digests; see .github/dependabot.yml.
ARG GO_IMAGE=golang:1.26-alpine@sha256:4d2cf55d41880773be5cf6ad35fbdd53d3555d44e476a7892594482eac973bbe
ARG RUNTIME_IMAGE=gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5

FROM --platform=$BUILDPLATFORM ${GO_IMAGE} AS build
WORKDIR /src

# Dependencies first: this layer is cached until go.mod/go.sum change.
COPY go.mod go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download && go mod verify

COPY . .

ARG TARGETOS
ARG TARGETARCH
ARG VERSION=dev
ARG COMMIT=unknown
ARG BUILD_DATE=unknown

# CGO off + -trimpath + stripped build ID keeps the binary static and free of
# host paths, which helps reproducibility. Tests run in CI, not in the image.
RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=0 GOOS=${TARGETOS} GOARCH=${TARGETARCH} \
    go build -trimpath -buildvcs=false \
      -ldflags="-s -w -buildid= \
        -X lab.local/inventory/internal/version.Version=${VERSION} \
        -X lab.local/inventory/internal/version.Commit=${COMMIT} \
        -X lab.local/inventory/internal/version.Date=${BUILD_DATE}" \
      -o /out/server ./cmd/server

FROM ${RUNTIME_IMAGE}
ARG VERSION=dev
ARG COMMIT=unknown
ARG BUILD_DATE=unknown
# Standard OCI labels. Provenance is the authoritative record; these are hints.
LABEL org.opencontainers.image.title="inventory-api" \
      org.opencontainers.image.description="Supply-chain security lab service" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${COMMIT}" \
      org.opencontainers.image.created="${BUILD_DATE}"

COPY --from=build /out/server /server
# distroless "nonroot" already runs as UID/GID 65532; state it explicitly so the
# Kubernetes runAsNonRoot check can verify it from the image config.
USER 65532:65532
EXPOSE 8080 9090
ENTRYPOINT ["/server"]
