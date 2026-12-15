set dotenv-filename := "image.env"
set dotenv-load

export image_name := env_var("IMAGE_NAME")
export repo_organization := env_var("REPO_ORGANIZATION")
export repo_name := env_var("REPO_NAME")
export base_image := env_var("BASE_IMAGE")
export kernel_flavor := env_var("KERNEL_FLAVOR")
export image_desc := env_var("IMAGE_DESC")
export image_keywords := env_var("IMAGE_KEYWORDS")
export image_logo_url := env_var("IMAGE_LOGO_URL")
export default_tag := env_var("DEFAULT_TAG")
export bib_image := env_var("BIB_IMAGE")

[private]
default:
    @just --list

# Check Just syntax
[group('Just')]
check:
    #!/usr/bin/env bash
    find . -type f -name "*.just" | while read -r file; do
    	echo "Checking syntax: $file"
    	just --unstable --fmt --check -f $file
    done
    echo "Checking syntax: Justfile"
    just --unstable --fmt --check -f Justfile

# Fix Just syntax
[group('Just')]
fix:
    #!/usr/bin/env bash
    find . -type f -name "*.just" | while read -r file; do
    	echo "Checking syntax: $file"
    	just --unstable --fmt -f $file
    done
    echo "Checking syntax: Justfile"
    just --unstable --fmt -f Justfile || { exit 1; }

# Shellcheck every script in the repo
[group('Just')]
lint:
    #!/usr/bin/env bash
    set -euo pipefail
    files=$(grep -rlE '^#!/usr/bin/(env )?(ba)?sh' build_files system_files)
    shellcheck -S warning $files
    echo "shellcheck OK"

# Clean build leftovers
[group('Utility')]
clean:
    #!/usr/bin/env bash
    set -eoux pipefail
    touch _build
    find *_build* -exec rm -rf {} \;
    rm -f previous.manifest.json changelog.md output.env
    rm -rf output/

[group('Utility')]
[private]
sudoif command *args:
    #!/usr/bin/env bash
    function sudoif(){
        if [[ "${UID}" -eq 0 ]]; then
            "$@"
        elif [[ "$(command -v sudo)" && -n "${SSH_ASKPASS:-}" ]] && [[ -n "${DISPLAY:-}" || -n "${WAYLAND_DISPLAY:-}" ]]; then
            sudo --askpass "$@" || exit 1
        elif [[ "$(command -v sudo)" ]]; then
            sudo "$@" || exit 1
        else
            exit 1
        fi
    }
    sudoif {{ command }} {{ args }}

# Kernel version of the base image (label ostree.linux), needed to pick the matching ublue akmods image
[group('Utility')]
kernel-version:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v skopeo >/dev/null; then
        skopeo inspect --retry-times 3 "docker://${base_image}" | jq -r '.Labels["ostree.linux"]'
    else
        podman pull -q "${base_image}" >/dev/null
        podman image inspect "${base_image}" | jq -r '.[0].Labels["ostree.linux"]'
    fi

# Digest of the base image currently published under its tag
[group('Utility')]
base-digest:
    #!/usr/bin/env bash
    set -euo pipefail
    skopeo inspect --retry-times 3 "docker://${base_image}" | jq -r '.Digest'

# Build the image: just build [target_image] [tag]
build $target_image=image_name $tag=default_tag:
    #!/usr/bin/env bash
    set -euox pipefail

    KERNEL_VERSION=$(just kernel-version)
    [[ -n "$KERNEL_VERSION" && "$KERNEL_VERSION" != null ]] || { echo "could not read ostree.linux label from ${base_image}"; exit 1; }
    # Fedora release of the base, from the kernel release (e.g. 7.3.5-ogc3.1.fc45.x86_64 -> 45)
    [[ "$KERNEL_VERSION" =~ \.fc([0-9]+)\. ]] || { echo "no .fcNN in kernel version ${KERNEL_VERSION}"; exit 1; }
    FEDORA_VERSION=${BASH_REMATCH[1]}
    BASE_DIGEST=$(just base-digest 2>/dev/null || echo unknown)

    BUILD_ARGS=()
    BUILD_ARGS+=("--build-arg" "BASE_IMAGE=${base_image}")
    BUILD_ARGS+=("--build-arg" "KERNEL_FLAVOR=${kernel_flavor}")
    BUILD_ARGS+=("--build-arg" "FEDORA_VERSION=${FEDORA_VERSION}")
    BUILD_ARGS+=("--build-arg" "KERNEL_VERSION=${KERNEL_VERSION}")
    BUILD_ARGS+=("--build-arg" "IMAGE_NAME=${image_name}")
    BUILD_ARGS+=("--build-arg" "REPO_ORGANIZATION=${repo_organization}")

    LABELS=()
    if [[ -z "$(git status -s)" ]]; then
        GIT_SHA=$(git rev-parse --short HEAD)
        LABELS+=("--label" "org.opencontainers.image.source=https://github.com/{{ repo_organization }}/{{ repo_name }}/blob/${GIT_SHA}/Containerfile")
        LABELS+=("--label" "org.opencontainers.image.revision=${GIT_SHA}")
        LABELS+=("--label" "org.opencontainers.image.version={{ default_tag }}.$(date +%Y%m%d)-${GIT_SHA}")
    fi
    LABELS+=("--label" "io.artifacthub.package.readme-url=https://raw.githubusercontent.com/{{ repo_organization }}/{{ repo_name }}/main/README.md")
    LABELS+=("--label" "io.artifacthub.package.keywords={{ image_keywords }}")
    LABELS+=("--label" "io.artifacthub.package.logo-url={{ image_logo_url }}")
    LABELS+=("--label" "org.opencontainers.image.created=$(date -u +%Y\-%m\-%d\T%H\:%M\:%S\Z)")
    LABELS+=("--label" "org.opencontainers.image.description={{ image_desc }}")
    LABELS+=("--label" "org.opencontainers.image.title={{ image_name }}")
    LABELS+=("--label" "org.opencontainers.image.vendor={{ repo_organization }}")
    LABELS+=("--label" "org.bc250.base-image=${base_image}")
    LABELS+=("--label" "org.bc250.base-digest=${BASE_DIGEST}")
    LABELS+=("--label" "ostree.linux=${KERNEL_VERSION}")

    podman build "${BUILD_ARGS[@]}" "${LABELS[@]}" --pull=newer --tag "${target_image}:${tag}" --file Containerfile .

# Rechunk the built image with rpm-ostree for smaller delta updates
ostree-rechunk $target_image=image_name $tag=default_tag:
    #!/usr/bin/env bash
    set -xeuo pipefail

    RPM_OSTREE_CHUNKER_IMAGE="localhost/${target_image}:${tag}"
    GRAPHROOT="$(podman info --format '{{ '{{.Store.GraphRoot}}' }}')"

    # --rootfs starts from an empty image config, so pass the built image's labels on.
    # The workflow's skip check reads org.bc250.base-digest and the revision label from the published image.
    # The rechunker writes containers.bootc, ostree.commit and ostree.final-diffid itself.
    mapfile -t LABELS < <(podman image inspect "${target_image}:${tag}" \
      | jq -r '.[0].Labels | to_entries[]
          | select(.key | IN("containers.bootc", "ostree.commit", "ostree.final-diffid") | not)
          | "--label=\(.key)=\(.value)"')

    podman run --rm --pull=never --privileged \
      --mount=type=image,src="${target_image}:${tag}",target=/rpm-ostree \
      --mount=type=bind,src=${GRAPHROOT},target=/run/host-container-storage,rw \
      --mount=type=tmpfs,target=/run/rpm-ostree-storage \
      --entrypoint /usr/bin/rpm-ostree \
      "${RPM_OSTREE_CHUNKER_IMAGE}" \
      compose build-chunked-oci \
      --max-layers 127 \
      --format-version=2 \
      --bootc \
      "${LABELS[@]}" \
      --rootfs /rpm-ostree \
      --output "containers-storage:[overlay@/run/host-container-storage+/run/rpm-ostree-storage]localhost/${target_image}:${tag}"

# Derive a variant tag from the (rechunked) image: just build-variant nomitigations [target_image] [tag]
build-variant $variant $target_image=image_name $tag=default_tag:
    #!/usr/bin/env bash
    set -euox pipefail
    podman build \
      --build-arg "BASE=localhost/${target_image}:${tag}" \
      --build-arg "VARIANT=${variant}" \
      --label "org.bc250.variant=${variant}" \
      --tag "${target_image}:${tag}-${variant}" --file Containerfile.variant .

# Generate default tag
[group('Utility')]
generate-default-tag $tag=default_tag:
    #!/usr/bin/env bash
    set -eoux pipefail
    echo "${tag}"

# Generate the list of tags for a build
[group('Utility')]
generate-build-tags $target_image=image_name $tag=default_tag:
    #!/usr/bin/env bash
    set -eoux pipefail

    DATE=$(date +%Y%m%d)
    BUILD_TAGS=()
    if [[ -z "$(git status -s)" ]]; then
        GIT_SHA=$(git rev-parse --short HEAD)
        BUILD_TAGS+=("${tag}-${DATE}-${GIT_SHA}")
    fi
    BUILD_TAGS+=("${tag}")
    BUILD_TAGS+=("${tag}-${DATE}")
    [[ "${tag}" == "{{ default_tag }}" ]] && BUILD_TAGS+=("latest")

    echo "${BUILD_TAGS[@]}"

# Tag the built image with the generated tags
[group('Utility')]
tag-images $target_image=image_name $tag=default_tag tags="":
    #!/usr/bin/env bash
    set -eoux pipefail

    IMAGE=$(podman inspect ${target_image}:${tag} | jq -r .[].Id)
    podman untag ${IMAGE}
    for tag in {{ tags }}; do
        podman tag $IMAGE "${target_image}:${tag}"
    done
    podman images

[group('Utility')]
[private]
image_name $target_image=image_name:
    #!/usr/bin/env bash
    set -eoux pipefail
    echo "${image_name}"

# Load a user-podman image into rootful podman (needed by bootc-image-builder)
_rootful_load_image $target_image=image_name $tag=default_tag:
    #!/usr/bin/env bash
    set -eoux pipefail

    if [[ -n "${SUDO_USER:-}" || "${UID}" -eq "0" ]]; then
        echo "Already root or running under sudo, no need to load image from user podman."
        exit 0
    fi

    set +e
    resolved_tag=$(podman inspect -t image "${target_image}:${tag}" | jq -r '.[].RepoTags.[0]')
    return_code=$?
    set -e

    USER_IMG_ID=$(podman images --filter reference="${target_image}:${tag}" --format "'{{ '{{.ID}}' }}'")

    if [[ $return_code -eq 0 ]]; then
        ID=$(just sudoif podman images --filter reference="${target_image}:${tag}" --format "'{{ '{{.ID}}' }}'")
        if [[ "$ID" != "$USER_IMG_ID" ]]; then
            COPYTMP=$(mktemp -p "${PWD}" -d -t _build_podman_scp.XXXXXXXXXX)
            just sudoif TMPDIR=${COPYTMP} podman image scp ${UID}@localhost::"${target_image}:${tag}" root@localhost::"${target_image}:${tag}"
            rm -rf "${COPYTMP}"
        fi
    else
        just sudoif podman pull "${target_image}:${tag}"
    fi

# Build a disk image (iso/qcow2/raw) from a container image with bootc-image-builder
_build-bib $target_image $tag $type $config: (_rootful_load_image target_image tag)
    #!/usr/bin/env bash
    set -euo pipefail

    args="--type ${type} "
    args+="--use-librepo=True "
    args+="--rootfs=btrfs"

    BUILDTMP=$(mktemp -p "${PWD}" -d -t _build-bib.XXXXXXXXXX)

    sudo podman run \
      --rm \
      -it \
      --privileged \
      --pull=newer \
      --net=host \
      --security-opt label=type:unconfined_t \
      -v $(pwd)/${config}:/config.toml:ro \
      -v $BUILDTMP:/output \
      -v /var/lib/containers/storage:/var/lib/containers/storage \
      "${bib_image}" \
      ${args} \
      "${target_image}:${tag}"

    mkdir -p output
    sudo mv -f $BUILDTMP/* output/
    sudo rmdir $BUILDTMP
    sudo chown -R $USER:$USER output/

# Build an installer ISO that installs this image (output/bootiso/install.iso)
[group('Disk images')]
build-iso $target_image=("localhost/" + image_name) $tag=default_tag: && (_build-bib target_image tag "anaconda-iso" "disk_config/iso.toml")

# Build a QCOW2 VM disk image (for testing the image in a VM)
[group('Disk images')]
build-qcow2 $target_image=("localhost/" + image_name) $tag=default_tag: && (_build-bib target_image tag "qcow2" "disk_config/disk.toml")
