{ config, pkgs, lib, inputs, ... }:

# Port convention:
# - 8080: Radeon VII hogs (services taking majority of VII VRAM)
# - 8081: Tesla V100 hogs (services taking majority of V100 VRAM)
# - 8082-8085: small fry
let
  engines = config.tower.llmEngines;
  engineEnv = config.tower.llmEngineEnv;
in {
  # MiniCPM5-2B (Q4_K_M + DSpark) on Radeon VII - dormant option
  systemd.services."model-minicpm5-vii" = {
    description = "Llama.cpp Server - MiniCPM5 2B Q4_K_M + DSpark (Dormant Option)";
    after = [ "network.target" ];
    unitConfig = {
      ConditionPathExists = "/cache/models";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      ExecStart = "${engines.llama_vulkan} " + lib.escapeShellArgs [
        "-m" "/cache/models/minicpm5-2b/MiniCPM5-2B-Q4_K_M.gguf"
        "-md" "/cache/models/minicpm5-2b/MiniCPM5-2.6B-DSpark.gguf"
        "--spec-type" "draft-dspark"
        "-dev" "Vulkan0"
        "-ngl" "99"
        "-devd" "Vulkan0"
        "-ngld" "99"
        "--host" "0.0.0.0"
        "--port" "8082"
        "-c" "32768"
        "--alias" "minicpm"
      ];
    };
  };

  # Qwen4-35B-A3B-Unbound (Q4_K_M + Vision + MTP) on Tesla V100
  systemd.services."model-qwen4-unbound-v100" = {
    description = "Llama.cpp Server - Qwen4 35B A3B Unbound Q4_K_M + Vision + MTP (V100)";
    after = [ "network.target" "nvidia-persistenced.service" ];
    wants = [ "nvidia-persistenced.service" ];
    unitConfig = {
      ConditionPathExists = "/cache/models/qwen4-35b-a3b-unbound/Q4_K_M/Qwen4-35B-A3B-Unbound-Q4_K_M-00001-of-00002.gguf";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      ExecStart = "${engines.llama_cuda} " + lib.escapeShellArgs [
        "-m" "/cache/models/qwen4-35b-a3b-unbound/Q4_K_M/Qwen4-35B-A3B-Unbound-Q4_K_M-00001-of-00002.gguf"
        "--mmproj" "/cache/models/qwen4-35b-a3b-unbound/mmproj-BF16.gguf"
        "-md" "/cache/models/qwen4-35b-a3b-unbound/MTP/mtp-Qwen4-35B-A3B-Unbound-Q8_0.gguf"
        "--spec-type" "draft-mtp"
        "--host" "0.0.0.0"
        "--port" "8081"
        "-dev" "CUDA0"
        "-ngl" "99"
        "-devd" "CUDA0"
        "-ngld" "99"
        "-lzm" "auto"
        "-c" "262144" # 256k context, q4_0 KV (Qwen4 native KV precision). If OOM on start, back off to 196608.
        "-ctk" "q4_0"
        "-ctv" "q4_0"
        "-t" "24"
        "--no-warmup"
        "--alias" "qwen4-unbound"
      ];
    };
  };

  # Qwen4-35B-A3B-Unbound (Q4_K_M + Vision + MTP) on RAM + Radeon VII (16 MoE layers on VII, 25 on CPU)
  systemd.services."model-qwen4-unbound-ram_vii" = {
    description = "Llama.cpp Server - Qwen4 35B A3B Unbound Q4_K_M + Vision + MTP (RAM + Radeon VII)";
    after = [ "network.target" ];
    unitConfig = {
      ConditionPathExists = "/cache/models/qwen4-35b-a3b-unbound/Q4_K_M/Qwen4-35B-A3B-Unbound-Q4_K_M-00001-of-00002.gguf";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      ExecStart = "${engines.llama_vulkan} " + lib.escapeShellArgs [
        "-m" "/cache/models/qwen4-35b-a3b-unbound/Q4_K_M/Qwen4-35B-A3B-Unbound-Q4_K_M-00001-of-00002.gguf"
        "--mmproj" "/cache/models/qwen4-35b-a3b-unbound/mmproj-BF16.gguf"
        "-md" "/cache/models/qwen4-35b-a3b-unbound/MTP/mtp-Qwen4-35B-A3B-Unbound-Q8_0.gguf"
        "--spec-type" "draft-mtp"
        "--host" "0.0.0.0"
        "--port" "8080"
        "-dev" "Vulkan0"
        "-ngl" "99"
        "-ncmoe" "25"
        "-devd" "Vulkan0"
        "-ngld" "99"
        "-lzm" "auto"
        "-c" "262144"
        "-ctk" "q4_0"
        "-ctv" "q4_0"
        "-t" "24"
        "--no-warmup"
        "--alias" "qwen4-unbound"
      ];
    };
  };

  # NemoChonk-Nano-95B-A7B (UD-Q8_K_XL + Vision + MTP) on RAM + Tesla V100 (300k ctx, 11GB GPU MoE cache)
  systemd.services."model-nemochonk-ram_v100" = {
    description = "Llama.cpp Server - NemoChonk Nano 95B A7B UD-Q8_K_XL (RAM + Tesla V100)";
    after = [ "network.target" "nvidia-persistenced.service" ];
    wants = [ "nvidia-persistenced.service" ];
    unitConfig = {
      ConditionPathExists = "/cache/models/nemochonk-nano-95b-a7b/UD-Q8_K_XL/NemoChonk-Nano-95B-A7B-Preview-UD-Q8_K_XL-00001-of-00002.gguf";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      LimitMEMLOCK = "infinity";
      MemoryMax = "115G";
      ExecStart = "${engines.llama_cuda} " + lib.escapeShellArgs [
        "-m" "/cache/models/nemochonk-nano-95b-a7b/UD-Q8_K_XL/NemoChonk-Nano-95B-A7B-Preview-UD-Q8_K_XL-00001-of-00002.gguf"
        "--mmproj" "/cache/models/nemochonk-nano-95b-a7b/mmproj-BF16.gguf"
        "-md" "/cache/models/nemochonk-nano-95b-a7b/mtp-NemoChonk-Nano-95B-A7B-Preview-Q8_0.gguf"
        "--spec-type" "draft-mtp"
        "--host" "0.0.0.0"
        "--port" "8081"
        "-dev" "CUDA0"
        "-ngl" "99"
        "-devd" "CUDA0"
        "-ngld" "99"
        "-cmoe"
        "-nr"
        "--moe-cache-mib" "11000"
        "--moe-cache-cpu-share" "0.5"
        "-ub" "2048"
        "-np" "1"
        "-c" "307200" # 300k context, q8_0 KV (31.1 GiB used / 1.4 GiB free on V100)
        "-ctk" "q8_0"
        "-ctv" "q8_0"
        "-t" "24"
        "--cpu-range" "0-23"
        "--cpu-strict" "1"
        "--no-warmup"
        "--alias" "nemochonk"
      ];
    };
  };

  # NemoChonk-Nano-95B-A7B (UD-Q8_K_XL + CPU Vision + MTP) on RAM + Radeon VII (300k ctx, V100 Free)
  systemd.services."model-nemochonk-ram_vii" = {
    description = "Llama.cpp Server - NemoChonk Nano 95B A7B UD-Q8_K_XL (RAM + Radeon VII, V100 Free)";
    after = [ "network.target" ];
    unitConfig = {
      ConditionPathExists = "/cache/models/nemochonk-nano-95b-a7b/UD-Q8_K_XL/NemoChonk-Nano-95B-A7B-Preview-UD-Q8_K_XL-00001-of-00002.gguf";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      LimitMEMLOCK = "infinity";
      MemoryMax = "115G";
      ExecStart = "${engines.llama_vulkan} " + lib.escapeShellArgs [
        "-m" "/cache/models/nemochonk-nano-95b-a7b/UD-Q8_K_XL/NemoChonk-Nano-95B-A7B-Preview-UD-Q8_K_XL-00001-of-00002.gguf"
        "--mmproj" "/cache/models/nemochonk-nano-95b-a7b/mmproj-BF16.gguf"
        "--no-mmproj-offload"
        "-md" "/cache/models/nemochonk-nano-95b-a7b/mtp-NemoChonk-Nano-95B-A7B-Preview-Q8_0.gguf"
        "--spec-type" "draft-mtp"
        "--host" "0.0.0.0"
        "--port" "8080"
        "-dev" "Vulkan0"
        "-ngl" "99"
        "-devd" "Vulkan0"
        "-ngld" "99"
        "-cmoe"
        "-nr"
        "-np" "1"
        "-c" "307200" # 300k context, q8_0 KV (14.6 GiB used / 1.8 GiB free on VII)
        "-ctk" "q8_0"
        "-ctv" "q8_0"
        "-t" "24"
        "--cpu-range" "0-23"
        "--cpu-strict" "1"
        "--no-warmup"
        "--alias" "nemochonk"
      ];
    };
  };

  # Muse-Glimmer-1.5-30B (NVFP4 + DFlash-2) sm_70 1CatRT Engine on Tesla V100 (315k ctx, int8 KV, ~1250 t/s PP, ~83 t/s TG)
  systemd.services."model-muse-glimmer-1cat" = {
    description = "1CatRT Server - Muse-Glimmer 1.5 30B NVFP4 + DFlash-2 (V100 SM70)";
    after = [ "network.target" "nvidia-persistenced.service" ];
    wants = [ "nvidia-persistenced.service" ];
    unitConfig = {
      ConditionPathExists = "/cache/models/muse-glimmer-1.5-30b-nvfp4";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      Environment = engineEnv.onecat;
      ExecStart = "${engines.onecat} " + lib.escapeShellArgs [
        "serve"
        "--model" "/cache/models/muse-glimmer-1.5-30b-nvfp4"
        "--dflash2-dir" "/cache/models/muse-glimmer-1.5-30b-assistant"
        "--cache-dir" "/cache/1cat-packs"
        "--tp" "1"
        "--devices" "0"
        "--kv-codec" "int8"
        "--gpu-memory-util" "0.95"
        "--max-concurrency" "1"
        "--prefill-chunk" "2048"
        "--served-name" "muse-glimmer"
        "--host" "0.0.0.0"
        "--port" "8081"
      ];
    };
  };

  # Muse-Glimmer-1.5-30B Uncensored (Bzzimmy NVFP4 + DFlash-2) sm_70 1CatRT Engine on Tesla V100
  systemd.services."model-muse-glimmer-uncensored-1cat" = {
    description = "1CatRT Server - Muse-Glimmer 1.5 30B Uncensored NVFP4 + DFlash-2 (V100 SM70)";
    after = [ "network.target" "nvidia-persistenced.service" ];
    wants = [ "nvidia-persistenced.service" ];
    unitConfig = {
      ConditionPathExists = "/cache/models/muse-glimmer-1.5-30b-nvfp4-uncensored";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      Environment = engineEnv.onecat;
      ExecStart = "${engines.onecat} " + lib.escapeShellArgs [
        "serve"
        "--model" "/cache/models/muse-glimmer-1.5-30b-nvfp4-uncensored"
        "--dflash2-dir" "/cache/models/muse-glimmer-1.5-30b-assistant"
        "--cache-dir" "/cache/1cat-packs"
        "--tp" "1"
        "--devices" "0"
        "--kv-codec" "int8"
        "--gpu-memory-util" "0.95"
        "--max-concurrency" "1"
        "--prefill-chunk" "2048"
        "--served-name" "muse-glimmer-uncensored"
        "--host" "0.0.0.0"
        "--port" "8081"
      ];
    };
  };

  # Hy4.1-flash (Q4_K_M + GPU Vision) on RAM + Radeon VII via ROCm/HIP (256k ctx, q8_0 KV, -ub 2048, V100 Free)
  systemd.services."model-hy41-flash-ram_vii" = {
    description = "Llama.cpp HIP Server - Hy4.1-flash Q4_K_M + Vision (RAM + Radeon VII, V100 Free)";
    after = [ "network.target" ];
    unitConfig = {
      ConditionPathExists = "/cache/models/hy4.1-flash/Hy4.1-flash-Q4_K_M-00001-of-00002.gguf";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      LimitMEMLOCK = "infinity";
      MemoryMax = "115G";
      ExecStart = "${engines.llama_rocm} " + lib.escapeShellArgs [
        "-m" "/cache/models/hy4.1-flash/Hy4.1-flash-Q4_K_M-00001-of-00002.gguf"
        "--mmproj" "/cache/models/hy4.1-flash/mmproj-Hy4.1-flash-Q8_0.gguf"
        "--host" "0.0.0.0"
        "--port" "8080"
        "-dev" "ROCm0"
        "-ngl" "99"
        "-cmoe"
        "-nr"
        "-np" "1"
        "-kvu"
        "-ub" "2048"
        "-c" "262144" # 256k context, q8_0 KV + GPU vision (~14.8 GiB used / ~1.6 GiB free on VII, ~92-133 t/s PP, ~14.8 t/s TG)
        "-ctk" "q8_0"
        "-ctv" "q8_0"
        "-t" "24"
        "--cpu-range" "0-23"
        "--cpu-strict" "1"
        "--no-warmup"
        "--chat-template-kwargs" "{\"preserved_thinking\": true}"
        "--alias" "hy4.1-flash"
      ];
    };
  };

  # Hy4.1-flash (Q4_K_M + DFly2.1 n=3 + on-demand GPU Vision) on RAM + Tesla V100 via chonk.cpp sm_70 HMMA/3bank/3T-AVX2/Frostpunk (256k ctx, q8_0 KV, 16G+2.6G borrow MoE cache, VII Free)
  systemd.services."model-hy41-flash-ram_v100" = {
    description = "Chonk.cpp CUDA Server - Hy4.1-flash Q4_K_M + DFly2.1 + Vision (RAM + Tesla V100, VII Free)";
    after = [ "network.target" "nvidia-persistenced.service" ];
    wants = [ "nvidia-persistenced.service" ];
    unitConfig = {
      ConditionPathExists = [
        "/cache/models/hy4.1-flash/Hy4.1-flash-Q4_K_M-00001-of-00002.gguf"
        "/cache/models/hy4.1-flash/Hy4.1-flash-DFly2.1-Q4_K_M.gguf"
        "/cache/chonk/llama_src/build/bin/llama-server"
      ];
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      LimitMEMLOCK = "infinity";
      MemoryMax = "115G";
      CPUAffinity = "0-23"; # EPYC 7402 physical cores (flip to "0-15" + -t 14 on EPYC 7F52)
      Environment = [
        "LD_LIBRARY_PATH=/run/opengl-driver/lib"
        "CUDA_VISIBLE_DEVICES=0"
        "CUDA_DEVICE_ORDER=PCI_BUS_ID"
        "CHONK_NVME_DIRECT_DECODE=0"
        "CHONK_HY4_FUSED_OPS=1"
        "CHONK_VOLTA_HMMA=1"
        "CHONK_PREFILL_3BANK=1"
        "CHONK_CPU_COLD_3T=1"
        "LLAMA_CHONK_CPU_COLD_MISS=1"
        "LLAMA_CHONK_CPU_COLD_ALLOW_APPROX=1"
        "LLAMA_CHONK_CPU_COLD_MAX_ROWS=4"
        "LLAMA_CHONK_CPU_COLD_MAX_PER_LAYER=64"
        "LLAMA_CHONK_CPU_COLD_MAX_CRF=1000000"
        "LLAMA_CHONK_CPU_COLD_THREADS=20"
        "LLAMA_CHONK_CPU_COLD_PROMOTE=1"
        "LLAMA_CHONK_CPU_COLD_PROMOTE_CRF=1.0"
        "LLAMA_CHONK_CPU_COLD_PROMOTE_MAX=2"
        "LLAMA_CHONK_CPU_COLD_PROMOTE_MIN_AGE=0"
        "LLAMA_CHONK_MOE_PREFETCH=0"
        "LLAMA_MOE_CACHE_STATS=1"
        "LLAMA_MMVQ_MXFP4_REUSE=0"
        "LLAMA_DRAFT_GPU_ARGMAX=1"
        "LLAMA_TARGET_GREEDY_ARGMAX=1"
        "LLAMA_CHONK_GRAPH_CACHE=1"
        "LLAMA_MOE_CACHE_SPLIT_JOIN=0"
        "LLAMA_MOE_PREFILL_STREAM_LOOKAHEAD=0"
        "LLAMA_MOE_CACHE_FILL_CTAS=8"
        "LLAMA_MOE_CACHE_BORROW=1"
        "LLAMA_MOE_CACHE_MAX_IN_GRAPH=32"
        "LLAMA_MOE_PREFILL_STREAM=1"
        "LLAMA_MOE_PREFILL_STREAM_SELECTIVE=1"
      ];
      ExecStart = "${engines.chonk_llama} " + lib.escapeShellArgs [
        "-m" "/cache/models/hy4.1-flash/Hy4.1-flash-Q4_K_M-00001-of-00002.gguf"
        "-md" "/cache/models/hy4.1-flash/Hy4.1-flash-DFly2.1-Q4_K_M.gguf"
        "--spec-type" "draft-dfly21"
        "--spec-draft-n-max" "3"
        "--mmproj" "/cache/models/hy4.1-flash/mmproj-Hy4.1-flash-Q8_0.gguf"
        "--mmproj-on-demand"
        "--host" "0.0.0.0"
        "--port" "8081"
        "-dev" "CUDA0"
        "-ngl" "99"
        "-devd" "CUDA0"
        "-ngld" "99"
        "-fit" "off"
        "-fa" "on"
        "-cmoe"
        "-lm" "none"
        "--moe-cache-mib" "15000"
        "--moe-cache-cpu-share" "0.0"
        "-np" "1"
        "-b" "4096"
        "-ub" "2048"
        "-c" "262144" # 256k ctx, q8_0 KV + DFly2.1 n=3 + on-demand vision + 16G+2.6G borrow MoE cache (~206-262 t/s PP, ~21.1-26.5 t/s TG)
        "-ctk" "q8_0"
        "-ctv" "q8_0"
        "-t" "20"
        "-tb" "20"
        "--no-warmup"
        "--chat-template-kwargs" "{\"preserved_thinking\": true}"
        "--alias" "hy4.1-flash"
      ];
    };
  };

  # Gemma-4-12B-it QAT (Q4_0 + MTP Q8_0 n=3) on Radeon VII via ROCm/HIP (256k ctx, f16 KV, ~3.56 GiB free, ~91-99 t/s TG)
  systemd.services."model-gemma4-12b-vii" = {
    description = "Llama.cpp HIP Server - Gemma-4 12B QAT Q4_0 + MTP Q8_0 (Radeon VII Grunt)";
    after = [ "network.target" ];
    unitConfig = {
      ConditionPathExists = "/cache/models/gemma-4-12b-it/gemma-4-12b-it-qat-q4_0.gguf";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      ExecStart = "${engines.llama_rocm} " + lib.escapeShellArgs [
        "-m" "/cache/models/gemma-4-12b-it/gemma-4-12b-it-qat-q4_0.gguf"
        "-md" "/cache/models/gemma-4-12b-it/MTP/mtp-gemma-4-12B-it-Q8_0.gguf"
        "--spec-type" "draft-mtp"
        "--spec-draft-n-max" "3"
        "--host" "0.0.0.0"
        "--port" "8080"
        "-dev" "ROCm0"
        "-ngl" "99"
        "-devd" "ROCm0"
        "-ngld" "99"
        "-np" "1"
        "-fa" "on"
        "-ub" "1024"
        "-b" "2048"
        "-c" "262144" # 256k native ctx, f16 KV + MTP Q8_0 (~12.8 GiB used / ~3.56 GiB free on VII, ~690/416 PP, ~91-99/79 TG)
        "-ctk" "f16"
        "-ctv" "f16"
        "--jinja"
        "--no-warmup"
        "--alias" "gemma4"
      ];
    };
  };

  # Amuse-Glummer-30B-v1 (Q4_K_M imatrix + vision + NVFP4 DFlash-2) on Tesla V100 via NInfer-all
  systemd.services."model-amuse-glummer-ninfer" = {
    description = "NInfer-all Server - Amuse-Glummer 30B v1 Q4_K_M + Vision + DFlash-2 (V100 SM70)";
    after = [ "network.target" "nvidia-persistenced.service" ];
    wants = [ "nvidia-persistenced.service" ];
    unitConfig = {
      ConditionPathExists = "/cache/models/amuse-glummer-30b-v1-ninfer/Amuse-Glummer-30B-v1-Q4_K_M-DFlash2-vision.ninfer";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      Environment = engineEnv.ninfer_serve;
      ExecStart = "${engines.ninfer_serve} " + lib.escapeShellArgs [
        "/cache/models/amuse-glummer-30b-v1-ninfer/Amuse-Glummer-30B-v1-Q4_K_M-DFlash2-vision.ninfer"
        "--cuda-backend" "12"
        "--device" "0"
        "--max-context" "716800"
        "--max-concurrency" "1"
        "--prefill-chunk" "2048"
        "--kv-dtype" "int8"
        "--vision"
        "--vision-residency" "resident"
        "--model-id" "amuse-glummer"
        "--host" "0.0.0.0"
        "--port" "8081"
      ];
    };
  };

  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          subject.isInGroup("users")) {
        var unit = action.lookup("unit");
        if (unit && unit.startsWith("model-")) {
          return polkit.Result.YES;
        }
      }
    });
  '';
}
