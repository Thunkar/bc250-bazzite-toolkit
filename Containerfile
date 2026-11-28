# bazzite-bc250: Bazzite (Steam Deck UI variant) tuned for the ASRock BC-250.
# Base is tracked by tag, so every scheduled build picks up the current Bazzite stable.
ARG BASE_IMAGE="ghcr.io/ublue-os/bazzite-deck:stable"
ARG KERNEL_FLAVOR="ogc"
# Fedora release of the base image, taken from the .fcNN suffix of KERNEL_VERSION. Set by `just build`.
ARG FEDORA_VERSION
# Kernel of the base image (label ostree.linux), e.g. 7.3.5-ogc3.1.fc45.x86_64. Set by `just build`.
ARG KERNEL_VERSION

# Build context (never copied into the final image, only bind-mounted).
# Stages run in parallel: every cache mount gets its own id so concurrent dnf runs never share a package cache.
FROM scratch AS ctx
COPY build_files /
COPY system_files /system_files
COPY cosign.pub /cosign.pub

# ublue akmods image for the exact base kernel: provides the matching kernel-devel RPM
FROM ghcr.io/ublue-os/akmods:${KERNEL_FLAVOR}-${FEDORA_VERSION}-${KERNEL_VERSION} AS akmods

# --- gfx1013: patched amdgpu (compute-queue lifecycle fixes) built against the base kernel ------------
FROM ${BASE_IMAGE} AS gfx1013-kmod
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=bind,from=akmods,source=/kernel-rpms,target=/tmp/kernel-rpms \
    --mount=type=cache,id=bc250-cache-kmod,dst=/var/cache \
    /ctx/gfx1013/build-kmod.sh /out

# --- gfx1013: patched RADV (async compute, DirectMesh, FSR4), x86_64 + i686 ----------------------------
FROM ${BASE_IMAGE} AS gfx1013-mesa
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=cache,id=bc250-cache-mesa,dst=/var/cache \
    /ctx/gfx1013/build-mesa.sh /out

# --- final image -----------------------------------------------------------------------------------
FROM ${BASE_IMAGE}
ARG IMAGE_NAME="bazzite-bc250"
ARG REPO_ORGANIZATION="thunkar"
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=bind,from=gfx1013-kmod,source=/out,target=/tmp/gfx1013-kmod \
    --mount=type=bind,from=gfx1013-mesa,source=/out,target=/tmp/gfx1013-mesa \
    --mount=type=cache,id=bc250-cache-final,dst=/var/cache \
    --mount=type=cache,id=bc250-log-final,dst=/var/log \
    IMAGE_NAME="${IMAGE_NAME}" REPO_ORGANIZATION="${REPO_ORGANIZATION}" /ctx/build.sh

RUN --mount=type=tmpfs,target=/run --network=none bootc container lint
