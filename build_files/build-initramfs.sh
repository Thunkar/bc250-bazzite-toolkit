#!/usr/bin/bash
# Regenerate the initramfs exactly like Bazzite does (see ublue-os/bazzite build_files/build-initramfs),
# so the amdgpu module picked up from /usr/lib/modules/<kver>/updates is the one used at early boot.
set -eoux pipefail
KREL=$(rpm -q kernel-core --qf '%{version}-%{release}.%{arch}')
/usr/bin/dracut --no-hostonly --kver "$KREL" --reproducible --zstd -v --add ostree --add fido2 -f "/usr/lib/modules/$KREL/initramfs.img"
chmod 0600 "/usr/lib/modules/$KREL/initramfs.img"
