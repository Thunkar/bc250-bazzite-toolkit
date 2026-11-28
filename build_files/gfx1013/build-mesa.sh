#!/usr/bin/bash
# Build the BC-250 (GFX1013) patched RADV (Mesa Vulkan driver for AMD) at the Mesa version shipped by
# the base image, x86_64 + i686, into /usr/lib/bc250-gfx1013/radv/. Compared to the stock driver:
#   - the dedicated compute queue is exposed and async compute works (always on with this driver)
#   - DirectMesh: mesh/task shaders, on by default on a BC-250 (RADV_DIRECTMESH=0 %command% turns them off)
#   - FSR4 INT8 path optimized for GFX1013
# Any problem with the build or with patches/mesa fails the image build. Warnings (OGC patch not published
# for this Mesa release, no published tarball checksum) are logged as ::warning:: and recorded in /out/STATUS.
set -uo pipefail

OUT=${1:-/out}
mkdir -p "$OUT"
STATUS=$OUT/STATUS; : > "$STATUS"
warn() { echo "::warning::gfx1013 mesa: $*"; echo "warning: $*" >> "$STATUS"; }
skip_all() { echo "::error::gfx1013 mesa: $*"; exit 1; }

MESA_VER=${MESA_VER:-$(rpm -q --qf "%{version}" mesa-vulkan-drivers.x86_64)} || skip_all "mesa-vulkan-drivers not found"
echo "base mesa: $MESA_VER"

# Arch-qualified names: with both arches requested dnf may otherwise satisfy a bare name with the i686 package only.
dnf5 -y install --setopt=install_weak_deps=False \
    gcc gcc-c++ libatomic.x86_64 libstdc++-devel.x86_64 meson ninja-build bison flex python3-mako python3-pyyaml \
    python3-packaging glslang pkgconf patch wayland-protocols-devel \
    libdrm-devel.x86_64 libxcb-devel.x86_64 libX11-devel.x86_64 libxshmfence-devel.x86_64 libXrandr-devel.x86_64 \
    wayland-devel.x86_64 expat-devel.x86_64 zlib-ng-compat-devel.x86_64 libzstd-devel.x86_64 libffi-devel.x86_64 \
    libXau-devel.x86_64 libXext-devel.x86_64 libXrender-devel.x86_64 \
    glibc-devel.i686 libstdc++-devel.i686 libatomic.i686 libffi-devel.i686 libXau-devel.i686 libXext-devel.i686 \
    libXrender-devel.i686 libdrm-devel.i686 libxcb-devel.i686 libX11-devel.i686 libxshmfence-devel.i686 \
    libXrandr-devel.i686 wayland-devel.i686 expat-devel.i686 zlib-ng-compat-devel.i686 libzstd-devel.i686 \
    >/tmp/dnf.log 2>&1 || { tail -20 /tmp/dnf.log; skip_all "installing build dependencies failed"; }

W=/tmp/build/mesa
mkdir -p "$W" && cd "$W" || skip_all "workdir"
TARBALL=mesa-${MESA_VER}.tar.xz
curl -fsSL --retry 3 -o "$TARBALL" "https://archive.mesa3d.org/${TARBALL}" || skip_all "mesa tarball ${TARBALL} not downloadable"
xz -t "$TARBALL" || skip_all "mesa tarball is not a valid xz archive"
# Mesa publishes the release checksum in the release notes, not next to the tarball.
EXPECTED=$(curl -fsSL --retry 3 "https://docs.mesa3d.org/relnotes/${MESA_VER}.html" 2>/dev/null | grep -m1 -oE "SHA256: [0-9a-f]{64}  ${TARBALL}" | grep -oE '[0-9a-f]{64}' || true)
if [[ -n $EXPECTED ]]; then
    echo "$EXPECTED  $TARBALL" | sha256sum --quiet -c || skip_all "mesa tarball checksum mismatch (expected $EXPECTED)"
    echo "mesa tarball checksum OK"
else
    warn "no published SHA256 for Mesa ${MESA_VER} (release notes missing); trusting the HTTPS download"
fi

TREE=$W/mesa
mkdir -p "$TREE" && tar xf "$TARBALL" -C "$TREE" --strip-components=1 || skip_all "extract failed"

# Bazzite ships Mesa from Terra with the OGC RADV patches; apply the same so only the BC-250 fixes differ.
# A patch OGC did not publish for this release is a warning; a published patch that does not apply is an error.
for p in radv-defaults vram-overcommit; do
    if curl -fsSL --retry 3 -o "ogc-$p.patch" "https://raw.githubusercontent.com/OpenGamingCollective/mesa/refs/tags/${MESA_VER}/$p.patch"; then
        (cd "$TREE" && patch -p1 -N -s < "$W/ogc-$p.patch") || skip_all "OGC $p.patch did not apply to Mesa ${MESA_VER}"
        echo "applied OGC $p.patch"
    else
        warn "OGC $p.patch not published for Mesa ${MESA_VER}, continuing without it"
    fi
done
for p in /ctx/gfx1013/patches/mesa/*.patch; do
    (cd "$TREE" && patch -p1 -N -s < "$p") || skip_all "$(basename "$p") did not apply to Mesa ${MESA_VER}"
    echo "applied $(basename "$p")"
done
echo "${MESA_VER}-bc250" > "$TREE/VERSION"   # visible as driverInfo "Mesa <ver>-bc250" in vulkaninfo / MangoHud

PREFIX=/usr/lib/bc250-gfx1013/radv
# shellcheck disable=SC2054  # commas belong to the option values (x11,wayland)
MESON_COMMON=(
    -Dvulkan-drivers=amd -Dgallium-drivers= -Dplatforms=x11,wayland -Dvideo-codecs=all
    -Dglx=disabled -Dllvm=disabled -Dvulkan-layers= -Dtools= -Dbuild-tests=false
    -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Degl=disabled -Dgbm=disabled -Dshared-glapi=disabled
    -Dlibunwind=disabled -Dvalgrind=disabled -Dlmsensors=disabled -Dandroid-libbacktrace=disabled -Dzstd=enabled
    -Dbuildtype=release -Db_ndebug=true -Dprefix="$PREFIX"
)

# i686 cross file: gcc -m32 on the x86_64 host; the 32-bit libstdc++ config header lives under the i686 triplet.
GXX_I686_INC="/usr/include/c++/$(gcc -dumpversion)/i686-redhat-linux"
[[ -f $GXX_I686_INC/bits/c++config.h ]] || skip_all "32-bit libstdc++ headers not found at $GXX_I686_INC"
sed "s|@GXX_I686_INC@|$GXX_I686_INC|" /ctx/gfx1013/cross-i686.txt > "$W/cross-i686.txt"

echo "building RADV x86_64"
meson setup "$TREE/build64" "$TREE" "${MESON_COMMON[@]}" -Dlibdir=lib64 > "$W/setup64.log" 2>&1 \
    || { tail -15 "$W/setup64.log"; skip_all "meson setup (x86_64) failed"; }
ninja -C "$TREE/build64" > "$W/build64.log" 2>&1 || { tail -30 "$W/build64.log"; skip_all "build (x86_64) failed"; }
DESTDIR=$OUT ninja -C "$TREE/build64" install > /dev/null 2>&1 || skip_all "install (x86_64) failed"

echo "building RADV i686"
meson setup "$TREE/build32" "$TREE" --cross-file "$W/cross-i686.txt" "${MESON_COMMON[@]}" -Dlibdir=lib > "$W/setup32.log" 2>&1 \
    || { tail -15 "$W/setup32.log"; skip_all "meson setup (i686) failed"; }
ninja -C "$TREE/build32" > "$W/build32.log" 2>&1 || { tail -30 "$W/build32.log"; skip_all "build (i686) failed"; }
DESTDIR=$OUT ninja -C "$TREE/build32" install > /dev/null 2>&1 || skip_all "install (i686) failed"

# RADV reads driconf from its own datadir: mirror the system's app workarounds and OGC defaults.
install -d "$OUT$PREFIX/share/drirc.d"
cp -f /usr/share/drirc.d/*.conf "$OUT$PREFIX/share/drirc.d/" 2>/dev/null || true
rm -rf "$OUT$PREFIX/include" "$OUT$PREFIX/lib64/pkgconfig" "$OUT$PREFIX/lib/pkgconfig"

for a in x86_64 i686; do
    [[ -r $OUT$PREFIX/share/vulkan/icd.d/radeon_icd.$a.json ]] || skip_all "ICD manifest for $a missing after install"
done
echo "ok mesa=${MESA_VER} radv x86_64+i686" >> "$STATUS"
cat "$STATUS"
exit 0
