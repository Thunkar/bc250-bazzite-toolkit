# bazzite-bc250

[Bazzite](https://bazzite.gg) (Steam Deck UI / HTPC variant) with every ASRock BC-250 tweak baked in.
Rebase once; updates follow Bazzite stable automatically.

```
ghcr.io/thunkar/bazzite-bc250:stable                 # CPU mitigations on (default)
ghcr.io/thunkar/bazzite-bc250:stable-nomitigations   # same image + mitigations=off (a few % more CPU; living-room box, Steam only)
```

Both tags come out of the same build; the second only adds one kernel-argument layer. Switch any time with `ujust bc250-mitigations on|off` or by rebasing to the other tag.

| In the image | Notes |
|---|---|
| GPU governor `cyan-skillfish-governor-smu`, enabled | package defaults; `ujust bc250-governor` to tune |
| 40 CU unlock tools (`bc250-cu-live-manager` + `umr`) | saved WGP table re-applied at boot |
| 8-core tools: SMU trial unlock + per-core health test | permanent unlock is a BIOS toggle |
| CPU overclock/undervolt (`bc250-detect` / `bc250-apply` + `stress`) | profile applied at boot once you install one |
| zswap (lz4, 25 %) + 32 GB swapfile, zram off, swappiness 120 | swapfile created on first boot |
| CPU mitigations toggle | on in `:stable`, off in `:stable-nomitigations`; `ujust bc250-mitigations` flips it locally |
| Kernel args from the image (`kargs.d`) | bootc applies them itself; on rpm-ostree-managed installs `bc250-kargs-sync.service` applies them on first boot (one extra reboot) |
| Suspend/hibernate disabled | broken on this board |
| `dmemcg-booster` masked | on kernel 7.3+ its VRAM protection makes gamescope abort when a game fills the 512 MiB carve-out (`Failed to pin framebuffer: -ENOMEM`) |
| `sshd` enabled | |
| OCCT launcher | binary downloaded on first boot (EULA forbids redistribution) |
| Patched `amdgpu` + RADV (gfx1013): async compute, 8-core GPU telemetry fix, DirectMesh mesh shaders, faster FSR4 | on by default when the patched module is loaded; see §5 |

Everything is driven by `ujust bc250-*` recipes. `ujust bc250-status` is the health check.

## 0. Hardware

- Power: 8-pin PCIe. Check the connector polarity against the docs before the first power-on. 300 W+ on 12 V recommended.
- Cooling: a real fan on the heatsink; the VRAM backplate also needs airflow.
- Display: DisplayPort, or a passive DP→HDMI adapter. Active adapters can black-screen.
- Storage: M.2 NVMe.

Reference: [amd-bc250-docs](https://elektricm.github.io/amd-bc250-docs/) (hardware, cooling, power, pinouts).

## 1. BIOS: MeiMeiDXE v3 (8-core unlock + ACPI fixes + boot logo)

Source: [Forbidden-Darkness/AMD-BC-250-UEFI-v2.2-Firmware-Menu-Script](https://github.com/Forbidden-Darkness/AMD-BC-250-UEFI-v2.2-Firmware-Menu-Script). Flashing writes the boot block; have a CH341A around if you cannot afford a brick.

1. FAT32 USB stick. Download the latest `release-*.7z` from the releases page and extract it to the root of the stick: `EFI/`, `Firmware/`, `menu.nsh`, `startup.nsh`. From an existing Linux install you can instead download `reboot-uefi.sh` next to the 7z and run `sudo bash reboot-uefi.sh` → option 4 (extract to USB) → option 2 (reboot into the USB).
2. Unplug the SSD. Boot from the stick; the EFI shell shows the firmware menu. Type the variant, e.g. `menu 02` (Bazzite boot logo) or `menu 01` (no logo). Wait until AFU finishes (minutes). Do not cut power.
3. Power off. Remove the stick. Clear CMOS: battery out for 60 s, or the CMOS jumper. Do not skip this.
4. Boot into setup (`Del`) and set:
   - Chipset → GFX Configuration: Integrated Graphics Controller = `Forces`, UMA Mode = `UMA_SPECIFIED`, UMA Frame Buffer Size = `512M`
   - Advanced → CPU Configuration: IOMMU = `Disabled`
   - Advanced → CPU settings: the MeiMeiDXE 8-core toggle. Leave it **Disabled** until you have tested the two hidden cores (§4).
   - `F10` save. Plug the SSD back in.

Coming from a stock BIOS with no display: the same stick works, the stock firmware boots the EFI shell from USB.

## 2. Install Bazzite

Either:

- bazzite.gg → Download → *Handheld/HTPC* → AMD → KDE → **bazzite-deck** ISO. Write it to a stick, install normally. Do **not** tick "create root account".
- Or the installer ISO built from this repo: Actions → *Build installer ISO* → run → download the artifact. It installs `bazzite-bc250` directly and §3 is not needed.

## 3. Rebase to this image

No reinstall needed: rebasing swaps the OS image and keeps `/etc`, `/home` and `/var`. Pick a tag (`stable` or `stable-nomitigations`):

```bash
rpm-ostree rebase ostree-unverified-registry:ghcr.io/thunkar/bazzite-bc250:stable
systemctl reboot
rpm-ostree rebase ostree-image-signed:docker://ghcr.io/thunkar/bazzite-bc250:stable
systemctl reboot
```

The first (unverified) rebase pulls the image's own signing policy; the second switches to signature-verified updates.
The first boot creates the swapfile, downloads OCCT in the background and, on rpm-ostree-managed systems (every Bazzite install so far; rpm-ostree ignores `/usr/lib/bootc/kargs.d`), stages the image's kernel arguments (zswap, `amdgpu.sched_policy=2`, `mitigations=off` on the nomitigations tag). `ujust bc250-status` then says a deployment is staged: reboot once more. Later local changes to those kargs are respected; `bc250.nokargsync` on the command line disables the sync.
Coming from a hand-tuned Bazzite with layered packages: see [Migrating a hand-tuned Bazzite install](#migrating-a-hand-tuned-bazzite-install) first.

## 4. Per-board unlocks (one time)

### 40 CU

```bash
ujust bc250-cu-manager        # press f, type accept, y  -> all 40 CUs live (not persistent yet)
```

Play something for a while (or FurMark). Stable → `ujust bc250-cu-manager`, press `w`, `y`: the table is saved to `/etc/bc250-cu-live-manager.conf` and re-applied at every boot by the shipped service.
Artifacts or hangs → the board has bad CUs: use `e` (editor) to toggle individual WGPs, apply, test, then `w`. Back to stock: `t` then `w`, or `sudo rm /etc/bc250-cu-live-manager.conf`.

### 8 cores

Cores 3 and 7 are masked, not fused. Test them before enabling them for good:

```bash
ujust bc250-8core apply       # SMU trial unlock (volatile: survives warm reboots, gone on power cycle)
sudo reboot                   # warm reboot -> 8 cores / 16 threads
ujust bc250-test-cores 60     # per-core stress-ng --verify; needs 0 failures on every core
```

Zero failures → enable the 8-core toggle in the BIOS (§1) so the unlock lives in firmware. Failures → leave it off; a power cycle returns to 6 cores.
After going to 8 cores redo the CPU overclock detection: the voltage curve changes.

### CPU overclock / undervolt

```bash
ujust bc250-oc detect                    # bc250-detect --keep -f 3850 -v 1150 (uses stress, a few minutes)
ujust bc250-oc detect -f 4000 -v 1275    # other targets; never above 1325 mV Vid
ujust bc250-oc enable overclock.conf     # install /etc/bc250-smu-oc.conf, apply now and at every boot
ujust bc250-oc disable                   # stock clocks after reboot
```

Known-good point on the author's board: 3850 MHz @ 1125 mV (`scale = -33`). Validate with OCCT before trusting it.

### GPU governor

Enabled by default with the package's safe curve. Config: `/etc/cyan-skillfish-governor-smu/config.toml`.

```bash
ujust bc250-governor edit      # edit + restart
ujust bc250-governor example   # author's curve: defaults minus 15 mV on every step >= 1500 MHz
ujust bc250-governor reset     # package defaults
```

Watch `cat /sys/class/drm/card*/device/pp_dpm_sclk` or MangoHud. Artifacts/black screens = raise voltage.

## 5. Async compute, mesh shaders and FSR4 (gfx1013 stack)

Stock Linux keeps the BC-250's compute queue disabled. The image builds, against the exact Bazzite kernel and Mesa version, the patch set from [MastaG/linux-cachyos-bc250](https://github.com/MastaG/linux-cachyos-bc250) (originally [DryhoppedIPA/bc250-gfx1013-fix](https://github.com/DryhoppedIPA/bc250-gfx1013-fix)):

- `amdgpu` (as `updates/amdgpu.ko`): compute-queue lifecycle fixes, 8-core GPU telemetry fix (MangoHud/`pp_dpm_sclk` work again with 8 cores), KFD/TTM fixes, sclk range 350–2230.
- RADV at `/usr/lib/bc250-gfx1013/radv` (64 + 32 bit). Shows up as `Mesa <ver>-bc250` in MangoHud.
  - Async compute: always on.
  - [DirectMesh](https://github.com/lonewolf0622/bc250meshtaskwork) by lonewolf0622: `VK_EXT_mesh_shader` (mesh and task shaders) and `VK_KHR_fragment_shader_barycentric`, so D3D12 games that need mesh shaders run through Proton. On by default on a BC-250.
  - FSR4: a faster INT8 path on GFX1013 (the patch author measured FSR 4.1.1 in Cyberpunk 2077 at about 4 ms OptiScaler latency instead of 6 ms). The game still needs FSR4 through Proton, for example with OptiScaler. `BC250_FSR4_DISABLE=1` turns off the shader-specific rewrites.

  MastaG's [docs/PATCHES.md](https://github.com/MastaG/linux-cachyos-bc250/blob/main/docs/PATCHES.md) documents every switch and the validation status of each patch.

Default: every Vulkan app of the session uses the patched RADV **only if** the patched module is loaded (`/sys/module/amdgpu/parameters/bc250_gfx1013_v33`). Otherwise stock, silently.

```bash
ujust bc250-gfx1013 status
ujust bc250-gfx1013 disable           # stock RADV for everything (log out / reboot to apply)
```

Steam launch options:

```
RADV_DIRECTMESH=0 %command%  # patched RADV without mesh shaders (try this first if a game hangs or renders wrong)
bc250-stock %command%        # stock RADV for one game
```

Async compute raises GPU load and voltage needs. Community reports: boards that were stable can green/black-screen; around +25 mV on the governor curve fixed it where needed. Not stable → raise voltage or `ujust bc250-gfx1013 disable`.

If Bazzite ships a kernel or Mesa the patches no longer apply to, the image build fails and no new image is published until the patches are updated. `ujust bc250-gfx1013 status` shows what was built.

## 6. Stress testing and monitoring

- OCCT: application menu → *OCCT*, or `ujust bc250-occt`. Good tests: CPU+RAM and 3D adaptive, variable load.
- FurMark (Flathub `com.geeks3d.furmark`): power delivery/cooling, not correctness.
- MangoHud / `nvtop` / `sensors` for clocks and temps. `amdgpu.sched_policy=2` and 8 cores do not affect them.

## Verify

```bash
ujust bc250-status
```

Expect: 8 cores, UMA 512 MB, governor active, CU table applied (after §4), zswap on / zram off / 32 G swapfile, suspend disabled, sshd running, patched amdgpu loaded.

## Updates and rollback

- `ujust update` (or `rpm-ostree upgrade`). The image is rebuilt when Bazzite stable changes or this repo changes (daily check).
- Bad update: `rpm-ostree rollback && systemctl reboot`. Keep a good deployment: `sudo ostree admin pin 0`.
- Switch tags (mitigations on/off) with `rpm-ostree rebase ostree-image-signed:docker://ghcr.io/thunkar/bazzite-bc250:<tag>`, or just `ujust bc250-mitigations on|off`.
- Back to stock Bazzite: `rpm-ostree rebase ostree-image-signed:docker://ghcr.io/ublue-os/bazzite-deck:stable`. Your `/etc` and `/var` (unlock tables, OC profile, swapfile) stay.

## Migrating a hand-tuned Bazzite install

If you followed the old manual guide (layered governor/umr/stress, manual kargs, local initramfs, home-dir scripts):

```bash
rpm-ostree rebase --uninstall cyan-skillfish-governor-smu --uninstall stress --uninstall umr \
    ostree-unverified-registry:ghcr.io/thunkar/bazzite-bc250:stable
systemctl reboot
```

then, once booted into the image:

```bash
# keep your zswap kargs: rpm-ostree does not read the image's kargs.d, the sync service only adds what is missing
rpm-ostree initramfs --disable                                                     # lz4 is built in
sudo rm -f /etc/systemd/system/bc250-cu-live-manager.service /etc/systemd/system/bc250-smu-oc.service   # image units take over
sudo sed -i '\|/var/swap/swapfile|d' /etc/fstab && sudo systemctl daemon-reload   # image swap unit takes over
rpm-ostree rebase ostree-image-signed:docker://ghcr.io/thunkar/bazzite-bc250:stable
systemctl reboot
```

`/etc/cyan-skillfish-governor-smu/config.toml`, `/etc/bc250-cu-live-manager.conf`, `/etc/bc250-smu-oc.conf` and the swapfile are kept as they are.

## Publishing / building your own

The GitHub Actions pipeline (`.github/workflows/build.yml`) builds, signs and pushes the image on every push to `main`, and once a day when Bazzite stable changed. To publish from a fork (or the first time):

1. `image.env`: `IMAGE_NAME`, `REPO_ORGANIZATION` (your GitHub user), optionally `BASE_IMAGE`.
2. Signing key: `COSIGN_PASSWORD="" cosign generate-key-pair`; commit `cosign.pub`; `gh secret set SIGNING_SECRET < cosign.key`. Never commit `cosign.key`.
3. Push. The first run takes ~1 h (kernel module + two RADV builds) and publishes `ghcr.io/<you>/<name>:stable`, `:stable-nomitigations`, `:latest` and dated tags, all signed.
4. GHCR creates the package **private**: repo → Packages → `<name>` → Package settings → *Change visibility* → Public, otherwise nobody else can pull it.
5. Optional installer ISO: Actions → *Build installer ISO* → Run → download the artifact.
6. Locally: `just build` (podman), `just build-variant nomitigations`, `just build-iso`, `just lint`, `just check`.

How the build works: `Containerfile` has three stages on top of `ghcr.io/ublue-os/bazzite-deck:stable`. `gfx1013/build-kmod.sh` fetches the matching `kernel-devel` from the ublue akmods image (the base's `ostree.linux` label picks the tag), downloads the kernel.org tarball plus the OGC `monolithic.patch`, applies `build_files/gfx1013/patches/kernel/`, builds `amdgpu.ko`. `gfx1013/build-mesa.sh` builds RADV from the Mesa release the base ships, with Bazzite's OGC patches plus `patches/mesa/`. `build.sh` installs packages, the pinned upstream tools (`build_files/sources.env`), `system_files/`, enables units, writes the container signature policy and regenerates the initramfs. A failure in either gfx1013 stage fails the build.

## Credits

- [elektricM/amd-bc250-docs](https://elektricm.github.io/amd-bc250-docs/) — the community docs this consolidates
- [filippor/cyan-skillfish-governor](https://github.com/filippor/cyan-skillfish-governor) — GPU governor
- [Forbidden-Darkness](https://github.com/Forbidden-Darkness/AMD-BC-250-UEFI-v2.2-Firmware-Menu-Script) — MeiMeiDXE BIOS
- [WinnieLV/bc250-cu-live-manager](https://github.com/WinnieLV/bc250-cu-live-manager), [duggasco/bc250-40cu-unlock](https://github.com/duggasco/bc250-40cu-unlock) — 40 CU
- [GabriWar/bc250-core-cu-unlock](https://github.com/GabriWar/bc250-core-cu-unlock) — 8-core unlock and core test
- [bc250-collective/bc250_smu_oc](https://github.com/bc250-collective/bc250_smu_oc) — CPU OC/UV
- [DryhoppedIPA/bc250-gfx1013-fix](https://github.com/DryhoppedIPA/bc250-gfx1013-fix), [MastaG/linux-cachyos-bc250](https://github.com/MastaG/linux-cachyos-bc250), [higorprado](https://github.com/higorprado/bc250-8core-telemetry-report) — compute queue, telemetry, Mesa patch set
- [lonewolf0622/bc250meshtaskwork](https://github.com/lonewolf0622/bc250meshtaskwork) — DirectMesh mesh/task shaders
- [dmorazasanchez/bc250-fsr4](https://github.com/dmorazasanchez/bc250-fsr4), [daniel-h-0/bc250-fsr4-fork](https://github.com/daniel-h-0/bc250-fsr4-fork) — FSR4 on GFX1013
- [Universal Blue](https://universal-blue.org) — Bazzite and the image template
