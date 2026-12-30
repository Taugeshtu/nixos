{ config, pkgs, lib, ... }:

# Engine definitions for Tower. Model services live in model-serving.nix.
#
# - llama-cpp-{vulkan,rocm,cuda}: Nix-built variants pinned to master b13698
# - onecat / chonk_llama: externally built binaries kept under /cache
# - ninfer_serve: hash-pinned upstream release (CUDA 12.9, sm60..89 incl. sm_70)

let
  llamaSrc = fetchTarball {
    url = "https://github.com/ggml-org/llama.cpp/archive/38eff1303a14f3a2e8fd0f8a3258622b5d633299.tar.gz";
    sha256 = "sha256-o+WRVcfGjn098jG3sGlMovdhJdHw5HSEGfpdh7voA9E=";
  };
  # Workaround for SWA + M-RoPE cell exhaustion: 2D image tokens share one pos.t,
  # so give M-RoPE DSA+SWA models +16384 SWA cells (~7 max-res images in one window).
  swaMropePostPatch = ''
    substituteInPlace src/llama-kv-cache-dsa-iswa.cpp \
      --replace-fail \
        'uint32_t size_swa = GGML_PAD(std::min(size_dsa, hparams.n_swa*(unified ? n_seq_max : 1) + n_ubatch), 256);' \
        'uint32_t size_swa = GGML_PAD(std::min(size_dsa, hparams.n_swa*(unified ? n_seq_max : 1) + n_ubatch + (hparams.use_mrope() ? 16384u : 0u)), 256);'
  '';

  # Upstream prebuilt Linux package: CUDA 12.9 backend covering Pascal through
  # Ada (sm_70 for Tesla V100). CUDA 13 dropped sm_70, so stay on this build.
  ninferAll = pkgs.stdenvNoCC.mkDerivation {
    pname = "ninfer-all";
    version = "2026-12-30.6";
    src = pkgs.fetchurl {
      url = "https://github.com/iamwavecut/ninfer-all/releases/download/2026-12-30.6/ninfer-linux-x64-cuda12.9-sm60-61-70-75-80-86-89-76fb72f0cc10.tar.zst";
      hash = "sha256-sauhU1QVFf8x0yoTY090lspTXAdy3PbLf9v6M9FUDPk=";
    };
    nativeBuildInputs = [ pkgs.gnutar pkgs.zstd ];
    dontUnpack = true;
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      tar --zstd -xf "$src" -C "$out" --strip-components=1
      chmod +x "$out"/ninfer "$out"/ninfer-serve "$out"/ninfer-calibrate \
        "$out"/ninfer_bench "$out"/ninfer-perplexity "$out"/ninfer-ngram-profile
      runHook postInstall
    '';
    meta = {
      description = "NInfer-all CUDA 12.9 (sm60..89) inference engine";
      homepage = "https://github.com/iamwavecut/ninfer-all";
      license = pkgs.lib.licenses.asl20;
      platforms = [ "x86_64-linux" ];
    };
  };
in {
  options.tower.llmEngines = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    description = "Absolute paths to inference engine executables.";
  };

  options.tower.llmEngineEnv = lib.mkOption {
    type = lib.types.attrsOf (lib.types.listOf lib.types.str);
    default = { };
    description = "Extra systemd Environment entries per engine.";
  };

  config = {
    # --- AI Inference: Pin llama.cpp to master b13698 (Hy4.1-flash + MoE mmap prefetch skip + Muse parser fix + DFlash-2) ---
    nixpkgs.overlays = [
      (final: prev: {
          llama-cpp-vulkan = prev.llama-cpp-vulkan.overrideAttrs (old:
            let
              shadercArchives = prev.lib.mapAttrs (_: s: prev.fetchurl s) (
                prev.lib.importJSON "${llamaSrc}/ggml/src/ggml-vulkan/cmake/shaderc/sources.json"
              );
              shadercSources = prev.runCommand "ggml-vulkan-shaderc-sources" { } ''
                unpack() { mkdir -p "$2"; tar -xzf "$1" --strip-components=1 -C "$2"; }
                unpack ${shadercArchives.shaderc} "$out"
                unpack ${shadercArchives.glslang} "$out/third_party/glslang"
                unpack ${shadercArchives.spirv-tools} "$out/third_party/spirv-tools"
                unpack ${shadercArchives.spirv-headers} "$out/third_party/spirv-headers"
              '';
            in {
              version = "b13698";
              src = llamaSrc;
              nativeBuildInputs = (prev.lib.filter (
                p: !(prev.lib.hasInfix "node" (p.name or "")) && !(prev.lib.hasInfix "npm" (p.name or ""))
              ) (old.nativeBuildInputs or [])) ++ [ prev.python3 ];
              cmakeFlags = (old.cmakeFlags or []) ++ [
                "-DLLAMA_SERVER_BUILD_FRONTEND=OFF"
                "-DLLAMA_BUILD_NUMBER=13698"
                "-DGGML_VULKAN_SHADERC_SOURCE_DIR=${shadercSources}"
              ];
              preConfigure = "";
              npmDeps = null;
              doCheck = false;
            });

          llama-cpp-rocm = (prev.llama-cpp.override {
            rocmSupport = true;
            rocmGpuTargets = [ "gfx906" ];
          }).overrideAttrs (old: {
            pname = "llama-cpp-rocm-gfx906";
            version = "b13698";
            src = llamaSrc;
            postPatch = (old.postPatch or "") + swaMropePostPatch;
            nativeBuildInputs = (prev.lib.filter (
              p: !(prev.lib.hasInfix "node" (p.name or "")) && !(prev.lib.hasInfix "npm" (p.name or ""))
            ) (old.nativeBuildInputs or [])) ++ [ prev.python3 ];
            cmakeFlags = (old.cmakeFlags or []) ++ [
              "-DLLAMA_SERVER_BUILD_FRONTEND=OFF"
              "-DLLAMA_BUILD_NUMBER=13698"
            ];
            preConfigure = "";
            npmDeps = null;
            doCheck = false;
          });

          llama-cpp-cuda = (prev.llama-cpp.override {
            cudaSupport = true;
            cudaPackages = prev.cudaPackages_12_9;
          }).overrideAttrs (old: {
            pname = "llama-cpp-cuda-sm70";
            version = "b13698";
            src = llamaSrc;
            postPatch = (old.postPatch or "") + swaMropePostPatch;
            nativeBuildInputs = (prev.lib.filter (
              p: !(prev.lib.hasInfix "node" (p.name or "")) && !(prev.lib.hasInfix "npm" (p.name or ""))
            ) (old.nativeBuildInputs or [])) ++ [ prev.python3 ];
            cmakeFlags = (prev.lib.filter (
              f: !(prev.lib.hasPrefix "-DCMAKE_CUDA_ARCHITECTURES=" (toString f))
            ) (old.cmakeFlags or [])) ++ [
              "-DCMAKE_CUDA_ARCHITECTURES=70"
              "-DLLAMA_SERVER_BUILD_FRONTEND=OFF"
              "-DLLAMA_BUILD_NUMBER=13698"
            ];
            preConfigure = "";
            npmDeps = null;
            doCheck = false;
          });
        })
    ];

    tower.llmEngines = {
      llama_vulkan = "${pkgs.llama-cpp-vulkan}/bin/llama-server";
      llama_rocm = "${pkgs.llama-cpp-rocm}/bin/llama-server";
      llama_cuda = "${pkgs.llama-cpp-cuda}/bin/llama-server";
      onecat = "/cache/1catrt/crates/target/release/onecat";
      chonk_llama = "/cache/chonk/llama_src/build/bin/llama-server";
      ninfer_serve = "${ninferAll}/bin/ninfer-serve";
    };

    tower.llmEngineEnv = {
      onecat = [ "LD_LIBRARY_PATH=/cache/1catrt/build/cpp:/run/opengl-driver/lib" ];
      ninfer_serve = [ "LD_LIBRARY_PATH=${ninferAll}/backends/cuda12:/run/opengl-driver/lib" ];
    };
  };
}
