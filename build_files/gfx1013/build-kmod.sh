#!/usr/bin/bash
# Build the BC-250 GFX1013 patched amdgpu module against the exact kernel of the base image.
# Never fails the image build: on any problem it logs a ::warning:: and leaves /out/STATUS explaining why.
set -uo pipefail

OUT=${1:-/out}
mkdir -p "$OUT"
skip() { echo "::warning::gfx1013 kernel module skipped: $*"; echo "skipped: $*" > "$OUT/STATUS"; exit 0; }

KREL=$(rpm -q kernel-core --qf '%{version}-%{release}.%{arch}') || skip "kernel-core not found"
KVER=$(rpm -q kernel-core --qf '%{version}')
KRELEASE=$(rpm -q kernel-core --qf '%{release}')
echo "base kernel: $KREL"

# OGC kernel releases look like ogc3.1.fc44 -> patch tag v7.2.3-ogc3 in OpenGamingCollective/linux
[[ $KRELEASE =~ ^ogc([0-9]+)\.[0-9]+\.fc[0-9]+$ ]] || skip "unsupported kernel release format '$KRELEASE' (expected ogcN.M.fcXX)"
OGC_TAG="v${KVER}-ogc${BASH_REMATCH[1]}"

# kernel.org tarball name: 7.3.0 -> linux-7.3.tar.xz, 7.2.3 -> linux-7.2.3.tar.xz
TAR_KVER=$KVER
[[ $TAR_KVER =~ ^([0-9]+\.[0-9]+)\.0$ ]] && TAR_KVER=${BASH_REMATCH[1]}
MAJOR=${KVER%%.*}

DEVEL=/tmp/kernel-rpms/kernel-devel-${KREL}.rpm
[[ -f $DEVEL ]] || skip "kernel-devel for $KREL not found in the akmods image (have: $(ls /tmp/kernel-rpms 2>/dev/null | tr '\n' ' '))"

dnf5 -y install --setopt=install_weak_deps=False \
    gcc make elfutils-libelf-devel openssl xz patch patchutils bc flex bison perl kmod binutils "$DEVEL" >/tmp/dnf.log 2>&1 \
    || { tail -20 /tmp/dnf.log; skip "installing build dependencies failed"; }

W=/tmp/build/kmod
mkdir -p "$W" && cd "$W" || skip "workdir"

echo "fetching linux-${TAR_KVER} (drivers/gpu/drm/amd only)"
curl -fsSL --retry 3 -o linux.tar.xz "https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x/linux-${TAR_KVER}.tar.xz" || skip "kernel tarball linux-${TAR_KVER}.tar.xz not downloadable"
tar xf linux.tar.xz --wildcards "linux-${TAR_KVER}/drivers/gpu/drm/amd" || skip "tarball extraction failed"
SRC=$W/linux-${TAR_KVER}

echo "fetching OGC ${OGC_TAG} monolithic patch"
curl -fsSL --retry 3 -o ogc.patch "https://github.com/OpenGamingCollective/linux/releases/download/${OGC_TAG}/monolithic.patch" || skip "OGC patch ${OGC_TAG} not downloadable"
filterdiff -p1 -i 'drivers/gpu/drm/amd/*' ogc.patch > ogc-amd.patch
if [[ -s ogc-amd.patch ]]; then
    (cd "$SRC" && patch -p1 -N -s < "$W/ogc-amd.patch") || skip "OGC amdgpu changes did not apply"
    echo "applied OGC amdgpu changes ($(grep -c '^+++ ' ogc-amd.patch) files)"
fi

for p in /ctx/gfx1013/patches/kernel/*.patch; do
    (cd "$SRC" && patch -p1 -N -s < "$p") || skip "$(basename "$p") did not apply to ${KVER}"
    echo "applied $(basename "$p")"
done

# The amdgpu trace headers are included relative to the kernel tree, so expose our sources there.
KDIR=/usr/src/kernels/$KREL
rm -rf "$KDIR/drivers/gpu/drm/amd" && ln -s "$SRC/drivers/gpu/drm/amd" "$KDIR/drivers/gpu/drm/amd"

echo "building amdgpu.ko"
if ! make -C "$KDIR" M="$SRC/drivers/gpu/drm/amd/amdgpu" modules -j"$(nproc)" > "$W/make.log" 2>&1; then
    grep -E "error|Error" "$W/make.log" | head -30
    skip "module build failed"
fi
KO=$SRC/drivers/gpu/drm/amd/amdgpu/amdgpu.ko
[[ $(modinfo -F vermagic "$KO") == "$KREL "* ]] || skip "vermagic mismatch: $(modinfo -F vermagic "$KO")"
[[ $(modinfo -F parm "$KO") == *bc250_gfx1013_v33* ]] || skip "marker parameter missing from built module"
strip --strip-debug "$KO"

install -D -m 0644 "$KO" "$OUT/usr/lib/modules/$KREL/updates/amdgpu.ko"
echo "$KREL" > "$OUT/KREL"
echo "ok kernel=${KREL} ogc=${OGC_TAG} size=$(du -h "$KO" | cut -f1)" > "$OUT/STATUS"
cat "$OUT/STATUS"
