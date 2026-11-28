# gfx1013 / BC-250 GPU stack patches

Origin: [DryhoppedIPA/bc250-gfx1013-fix](https://github.com/DryhoppedIPA/bc250-gfx1013-fix) (compute-queue research),
maintained and extended for current kernels/Mesa in [MastaG/linux-cachyos-bc250](https://github.com/MastaG/linux-cachyos-bc250)
(commit pinned in `build_files/sources.env`). Files are copied verbatim from MastaG unless noted.
The kernel patches come from MastaG commit `5c20b6c`. The Mesa patches come from commit `0bf08ce` (MastaG's stable
series for Mesa 26.3.1).

## kernel (amdgpu, built as `updates/amdgpu.ko` against the base kernel)

| file | what |
|---|---|
| `0001-bc250-8core-telemetry-gpu-activity.patch` | fixes GPU clock / activity readout once 8 cores are enabled (MangoHud, `pp_dpm_sclk`); auto-detects core count, no-op on 6 cores |
| `0002-gfx1013-pasid-tlb-invalidation.patch` | compute-queue lifecycle fix (v33) |
| `0003-gfx1013-compute-gfxoff-guard.patch` | compute-queue lifecycle fix (v33) |
| `0004-bc250-kfd-flush-tlb-by-runlist.patch` | KFD TLB flush path that works on this die |
| `0005-amdgpu-ttm-null-page-guard.patch` | NULL guard on partial TTM population |
| `0006-cyan-skillfish-sclk-range.patch` | kernel sclk limits 350–2230 MHz (matches the governor's range) |
| `0007-bc250-40cu-unlock-modparam.patch` | duggasco's 40 CU unlock as `amdgpu.bc250_cc_write_mode` (default 0 = off; the image uses the UMR live manager instead) |
| `0008-bc250-gfx1013-marker-param.patch` | this repo: read-only `amdgpu.bc250_gfx1013_v33` so userspace can tell the patched module apart |

Applied on top of the OGC kernel's own amdgpu changes (`monolithic.patch` filtered to `drivers/gpu/drm/amd`).

## mesa (RADV only, installed under `/usr/lib/bc250-gfx1013/radv`)

| file | what |
|---|---|
| `0001-gfx1013-compute-queue-fix.patch` | expose the ACE compute queue + async-compute threadgroup workaround (async compute, always on with this driver) |
| `0002-bc250-directmesh.patch` | DirectMesh v1.4 (lonewolf0622): mesh/task shaders and fragment-shader barycentrics; on by default on a BC-250, `RADV_DIRECTMESH=0` turns it off. **Changed here:** `radv_bc250_dgc_requirements()` masks `memoryTypeBits` with `device->memory_types_allowed`, as Mesa 26.3.1 does for its own DGC requirements |
| `0003-bc250-fsr4-v3.patch` | FSR4 INT8 path: deferred SDot lowering into 24-bit multiply-accumulate chains |
| `0004-bc250-fsr4-combined-unroll.patch` | FSR4: shader-identity-gated rewrites of the dot/convolution loops |
| `0005-bc250-fsr4-imageprep-texture.patch` | FSR4: image-preparation and texture shader candidates |
| `0006-bc250-fsr4-resolution-variants.patch` | FSR4: 1080p and 4K+ shader buckets, 8K masked-store guard |
| `0007-bc250-fsr4-production-defaults.patch` | FSR4: turns the 0005/0006 switches on by default; `BC250_FSR4_DISABLE=1` turns off the shader-specific rewrites |

These replace this repository's earlier `0002`-`0004` (mesh/task plumbing, mesh queries and the `RADV_GFX103=1`
override). MastaG retired them because they only worked in Final Fantasy VII Rebirth and task shaders never worked.

If a patch stops applying on a new kernel or Mesa release, the image build fails.
