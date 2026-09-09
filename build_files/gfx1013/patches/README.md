# gfx1013 / BC-250 GPU stack patches

Origin: [DryhoppedIPA/bc250-gfx1013-fix](https://github.com/DryhoppedIPA/bc250-gfx1013-fix) (compute-queue research),
maintained and extended for current kernels/Mesa in [MastaG/linux-cachyos-bc250](https://github.com/MastaG/linux-cachyos-bc250)
(commit pinned in `build_files/sources.env`). Files are copied verbatim from MastaG unless noted.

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
| `0002-gfx1013-mesh-task-shaders.patch` | native mesh/task shader support, only active on the GFX10.3 path |
| `0003-gfx1013-taskmesh-queries.patch` | mesh/task pipeline statistics queries |
| `0004-radv-gfx103.patch` | `RADV_GFX103=1` promotes the device to the GFX10.3 path (mesh shaders) per process; off by default |

If a patch stops applying on a new kernel or Mesa release the build logs a `::warning::` and ships the image without that part.
