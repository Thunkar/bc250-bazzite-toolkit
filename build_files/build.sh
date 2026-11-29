#!/usr/bin/bash
# Final image stage for bazzite-bc250. Runs inside the base image (bazzite-deck:stable) with:
#   /ctx                  this repo's build_files + system_files + cosign.pub
#   /tmp/gfx1013-kmod     output of gfx1013/build-kmod.sh
#   /tmp/gfx1013-mesa     output of gfx1013/build-mesa.sh
set -ouex pipefail

IMAGE_NAME=${IMAGE_NAME:-bazzite-bc250}
REPO_ORGANIZATION=${REPO_ORGANIZATION:-thunkar}
IMAGE_REF="ghcr.io/${REPO_ORGANIZATION}/${IMAGE_NAME}"

echo "::group::system files"
cp -avf /ctx/system_files/. /
echo "::endgroup::"

echo "::group::packages"
# GPU governor (filippor), UMR (register access for the 40 CU live manager), stress (bc250-detect).
dnf5 -y copr enable filippor/bazzite
dnf5 -y install --setopt=install_weak_deps=False cyan-skillfish-governor-smu umr stress
dnf5 -y copr disable filippor/bazzite
echo "::endgroup::"

echo "::group::upstream BC-250 tools"
/ctx/fetch-upstream.sh
echo "::endgroup::"

echo "::group::gfx1013 (patched amdgpu + RADV)"
install -d /usr/lib/bc250-gfx1013 /usr/share/bc250
{
    echo "kmod: $(cat /tmp/gfx1013-kmod/STATUS 2>/dev/null || echo 'stage output missing')"
    echo "mesa: $(grep -E '^ok|^warning' /tmp/gfx1013-mesa/STATUS 2>/dev/null | paste -sd';' || echo 'stage output missing')"
} > /usr/lib/bc250-gfx1013/BUILD-INFO
KREL=$(cat /tmp/gfx1013-kmod/KREL)
[[ $KREL == "$(rpm -q kernel-core --qf '%{version}-%{release}.%{arch}')" ]] || { echo "::error::gfx1013 kmod built for $KREL but the image kernel differs"; exit 1; }
install -D -m 0644 "/tmp/gfx1013-kmod/usr/lib/modules/$KREL/updates/amdgpu.ko" "/usr/lib/modules/$KREL/updates/amdgpu.ko"
depmod -a "$KREL"
[[ $(modinfo -n -k "$KREL" amdgpu) == *"/updates/amdgpu.ko" ]]
# KFD scheduling policy used by the upstream fix on its patched boot entry (only affects KFD/ROCm queues)
printf 'kargs = ["amdgpu.sched_policy=2"]\n' > /usr/lib/bootc/kargs.d/20-bc250-gfx1013.toml
[[ -r /tmp/gfx1013-mesa/usr/lib/bc250-gfx1013/radv/share/vulkan/icd.d/radeon_icd.x86_64.json ]] || { echo "::error::gfx1013 mesa stage produced no RADV"; exit 1; }
cp -a /tmp/gfx1013-mesa/usr/lib/bc250-gfx1013/. /usr/lib/bc250-gfx1013/
cat /usr/lib/bc250-gfx1013/BUILD-INFO
echo "::endgroup::"

echo "::group::services"
systemctl enable sshd.service
systemctl enable cyan-skillfish-governor-smu.service
systemctl enable bc250-cu-live-manager.service      # no-op until a WGP table is saved
systemctl enable bc250-smu-oc.service               # no-op until an OC profile is installed
systemctl enable bc250-swapfile.service var-swap-swapfile.swap
systemctl enable bc250-occt-fetch.service
systemctl enable bc250-kargs-sync.service         # rpm-ostree ignores kargs.d; this applies it (no-op under bootc)
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target
# dmemcg-booster gives the foreground game dmem VRAM protection. Since kernel 7.3, gamescope then cannot evict game
# buffers to pin its scanout buffer in the 512 MiB carve-out ("Failed to pin framebuffer: -ENOMEM"), and the session
# aborts. VRAM and GTT are the same GDDR6 on a BC-250, so the protection gains nothing.
systemctl mask dmemcg-booster-system.service
systemctl --global mask dmemcg-booster-user.service
echo "::endgroup::"

echo "::group::ujust"
echo 'import "/usr/share/ublue-os/just/60-bc250.just"' >> /usr/share/ublue-os/justfile
echo "::endgroup::"

echo "::group::container signature policy for ${IMAGE_REF}"
install -D -m 0644 /ctx/cosign.pub "/etc/pki/containers/${IMAGE_NAME}.pub"
cat > "/etc/containers/registries.d/${IMAGE_NAME}.yaml" <<YAML
docker:
  ${IMAGE_REF}:
    use-sigstore-attachments: true
YAML
jq --arg repo "$IMAGE_REF" --arg key "/etc/pki/containers/${IMAGE_NAME}.pub" \
   '.transports.docker[$repo] = [{"type":"sigstoreSigned","keyPath":$key,"signedIdentity":{"type":"matchRepository"}}]' \
   /etc/containers/policy.json > /tmp/policy.json
install -m 0644 /tmp/policy.json /etc/containers/policy.json
echo "::endgroup::"

echo "::group::image info"
{
    echo "bazzite-bc250 built $(date -u +%Y-%m-%dT%H:%MZ) from $(grep -E '^IMAGE_ID=' /usr/lib/os-release | cut -d= -f2 | tr -d '"')"
    echo "kernel $(rpm -q kernel-core --qf '%{version}-%{release}') mesa $(rpm -q --qf '%{version}' mesa-vulkan-drivers.x86_64) governor $(rpm -q cyan-skillfish-governor-smu --qf '%{version}')"
    cat /usr/lib/bc250-gfx1013/BUILD-INFO
} > /usr/share/bc250/IMAGE-INFO
echo "::endgroup::"

echo "::group::initramfs (patched amdgpu must be in early boot)"
/ctx/build-initramfs.sh
echo "::endgroup::"

echo "::group::cleanup"
dnf5 clean all
rm -rf /tmp/* || true
# Same as Bazzite's finalize: /var must be empty in the image (tmpfiles.d recreates it), /var/cache is a build cache mount
find /var/* -maxdepth 0 -type d \! -name cache -exec rm -fr {} \;
mkdir -p /var/tmp
chmod -R 1777 /var/tmp
echo "::endgroup::"
