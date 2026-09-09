Reference: https://elektricm.github.io/amd-bc250-docs/getting-started/quick-start/

## 1. Flash bios
Guide https://elektricm.github.io/amd-bc250-docs/bios/flashing/
Version BC250_3.00_CHIPSETMENU.ROM
Remember to clear CMOS!!
VRAM to 512, IOMMU disabled => https://elektricm.github.io/amd-bc250-docs/bios/flashing/#step-7-bios-configuration
## 2. Install bazzite
https://bazzite.gg/
 1. Click download bazzite
 2. Select your hardware
 3. "Home Theater PC"
 4. Vendor = "AMD"
 5. Desktop = "KDE"
 6. Download "bazzite-deck"
Bazzite-deck is the version of bazzite that has gaming mode, perfect for tv.
Install normally. Set up an account and password, but do **not** mark the checkbox about creating a root account.

## 3. Set up GPU governor
https://elektricm.github.io/amd-bc250-docs/system/governor/?h=governor#ps5gpu-bc250-gui-controller-new
```bash
sudo dnf copr enable filippor/bazzite
rpm-ostree install cyan-skillfish-governor-smu
systemctl reboot
# After reboot:
sudo systemctl enable --now cyan-skillfish-governor-smu.service
```

## 4. Zram to zswap
Zram and dynamic vram allocation doesn't play nicely. switch to zswap.
https://www.youtube.com/watch?v=A6juAoY70aU

```bash
sudo rpm-ostree kargs --append-if-missing=zswap.enabled=1 
sudo rpm-ostree kargs --append-if-missing=zswap.max_pool_percent=25 
sudo rpm-ostree kargs --append-if-missing=zswap.compressor=lz4 
sudo rpm-ostree kargs --append-if-missing=systemd.zram=0 
sudo rpm-ostree initramfs --enable --arg=--add-drivers --arg=lz4

sudo reboot

// After reboot

sudo swapoff -a
sudo rm -rf /var/swap
sudo btrfs subvolume create /var/swap

sudo rpm-ostree install policycoreutils-python-utils
sudo reboot

// After reboot

sudo semanage fcontext -a -t var_t "/var/swap(/.*)?" 
sudo restorecon -Rv /var/swap
sudo btrfs filesystem mkswapfile --size 32G /var/swap/swapfile
sudo semanage fcontext -a -t swapfile_t "/var/swap/swapfile"
sudo restorecon -v /var/swap/swapfile
sudo sed -i '\|/var/swap/swapfile|d' /etc/fstab
echo "/var/swap/swapfile none swap defaults,nofail 0 0" | sudo tee -a /etc/fstab
sudo swapon -a
echo "vm.swappiness=120" | sudo tee /etc/sysctl.d/99-swappiness.conf
sudo sysctl -p /etc/sysctl.d/99-swappiness.conf

sudo reboot

```


🔍 Final Verification Checklist:

Run: 
```bash 
rpm-ostree kargs 
cat /sys/module/zswap/parameters/enabled 
cat /sys/module/zswap/parameters/max_pool_percent 
cat /proc/sys/vm/swappiness 
swapon --show 
```

You should see:

- zswap.enabled=1
- max_pool_percent = 25
- swappiness = 120
- 32G swapfile active

## 5. Switch to bazzite testing (based on fedora 44, skip if stable already in fedora 44)

```bash
# Optional line: pin your current stable installation
sudo ostree admin pin 0

# Rebase to testing branch keeping all your changes
rpm-ostree rebase ostree-image-signed:docker://ghcr.io/ublue-os/bazzite-deck:testing

sudo reboot
```

It has some problems, but works way better than the old kernel.
## 6. Overclock/undervolt

CPU overclock/undervolt: https://github.com/bc250-collective/bc250_smu_oc

GPU overclock/undervolt: Via governor. **Config File:** `/etc/cyan-skillfish-==governor==-smu/config.toml` , command to restart the governor: `sudo systemctl restart cyan-skillfish-governor-smu`

I can do this for you. Some reference from my board that seems stable:
- CPU 3850MHz@1125mV
- GPU -15mv on all >= 1500MHz steps.

## 7. Sleep 
Sleep/suspend is broken on this board. Disable it both in KDE and gaming mode.

