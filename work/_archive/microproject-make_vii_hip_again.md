# Microproject: Make VII HIP Again

- [[05_WORK]], [[nixOS]], [[Tower]], [[microproject]]

## Goal
Get a working ROCm/HIP build of mainline `llama.cpp` (`b13698`+) targeting **Radeon VII (`gfx906`)** on Tower so `Hy4.1-flash` (and future VII+RAM hybrid models) can run on HIP instead of Mesa RADV Vulkan — keeping the Tesla V100 100% free for Muse-Glimmer (`model-muse-glimmer-uncensored-1cat.service`).

Success target: beat the current RADV Vulkan baseline on `Hy4.1-flash Q4_K_M` (`~10.0 t/s` TG / `~31.8 t/s` PP at 256k `q8_0` KV) and close the gap toward V100's `~14.5 t/s` TG / `~46 t/s` PP.

## Context & Measured Evidence (2026-12-25)
- **Hardware**: AMD Radeon VII (`gfx906`, Vega 20, 16 GiB HBM2 1 TB/s, full 16G ReBAR, 200W limit in `hosts/tower/hardware.nix`). `/dev/kfd` is already present (`crw-rw-rw- root render`).
- **Model**: `/cache/models/hy4.1-flash/Hy4.1-flash-Q4_K_M-00001-of-00002.gguf` (92G backbone + 34G Engram `00002` + 681M `mmproj-Hy4.1-flash-Q8_0.gguf`, from `Xylolabs/Hy4.1-flash-GGUF`).
- **Current NixOS state**:
  - `hosts/tower/default.nix` pins `llama-cpp-vulkan` to `b13698` (`38eff1303a14f3a2e8fd0f8a3258622b5d633299`).
  - Default `nixpkgs` ships ROCm `7.2.4` (`rocmPackages_6` is gone). AMD dropped official `gfx906` support from default `rocblas` / Tensile after ROCm 6.3/6.4.
  - Mainline `llama.cpp` `b13698` already supports `Hy4.1-flash` on HIP (same `ggml-cuda` backend compiled via `hipcc`).

### Baseline Benchmarks (`Hy4.1-flash Q4_K_M`, `-c 262144 -np 1 -ub 512 -ctk q8_0 -ctv q8_0 -cmoe -nr`)
- **Radeon VII (`Vulkan0`, RADV)**: `31.83 t/s` PP (1232 tok) | `9.74–10.04 t/s` TG (~100 ms/tok), `2946 MiB` VRAM free.
- **Radeon VII (`Vulkan0`, repack ON)**: `32.52 t/s` PP | `9.99–10.22 t/s` TG (~98 ms/tok) — repack barely mattered.
- **Tesla V100 (`Vulkan1`, NVIDIA Vulkan)**: `46.08 t/s` PP (516 tok) | `14.24–14.80 t/s` TG (~68 ms/tok).

Same 0-GPU-MoE workload (`-cmoe`, all 41 MoE layers on EPYC CPU) → **~32 ms/token gap** purely on GPU side.

### Hardware GPU Timestamp Proof (`GGML_VK_PERF_LOGGER=1 GGML_VK_PERF_LOGGER_CONCURRENT=1`)
Single steady-state layer (`-ncmoe 41`):
- Whole layer (GPU clock only): VII `2.03 ms` vs V100 `1.14 ms` (`+0.89 ms/layer × ~41 ≈ +36 ms/tok`).
- `MUL_MAT_VEC q8_0 (3072×1536)` ×2: VII `144.6 µs` (130 GF/s) vs V100 `48.1 µs` (392 GF/s) — 3.0× slower.
- `RMS_NORM (12288)` ×3: VII `130.1 µs` vs V100 `45.1 µs` — 2.9× slower.
- `RMS_NORM+MUL (3072)` ×4: VII `69.4 µs` vs V100 `27.7 µs` — 2.5× slower.
- `TOPK_MOE_SIGMOID`: VII `35.5 µs` vs V100 `20.5 µs` — 1.7× slower.

Takeaway: bottleneck is inside-GPU RADV small-dispatch / generic SPIR-V overhead on Vega 20 (`wave64`), not just CPU↔GPU sync. HIP brings hand-tuned GCN5/wave64 kernels, HIP Graphs, and HSA/AQL user-mode queues.

## Plan / Paths to Investigate
- [ ] **Fast validation first**: check whether a quick container or standalone ROCm build (`HSA_OVERRIDE_GFX_VERSION=9.0.6`, `llama.cpp` `b13698`+) actually delivers the expected `+3–5 t/s` TG and `+10–15 t/s` PP on `Hy4.1-flash` before committing NixOS overlay complexity.
- [ ] **Check NixOS packaging options**:
  - Option A: Override `pkgs.llama-cpp-rocm` on ROCm `7.2.4` with `-DAMDGPU_TARGETS=gfx906` (check whether `rocblas` needs a `gpuTargets = [ "gfx906" ]` rebuild or if `ggml-hip` / community `gfx906` patches work cleanly).
  - Option B: Pin a secondary `nixpkgs` rev that still has cached ROCm `6.3`/`6.4` `rocblas` with `gfx906` (avoiding a multi-hour Tensile source build).
  - Option C: Keep `llama-cpp-vulkan` untouched and expose `llama-cpp-rocm` under a separate package/binary (e.g. `llama-server-hip`) so V100/Vulkan services are unaffected.
- [ ] **Benchmark HIP vs RADV** on `Hy4.1-flash Q4_K_M` (`-c 262144`, `q8_0` vs `f16` KV, `--mmproj` GPU vs CPU, check VRAM headroom on 16 GiB VII).
- [ ] **Freeze winner**: add `model-hy41-flash-ram_vii` systemd service to `hosts/tower/model-serving.nix` (port `8080`, `MemoryMax = "115G"`).
