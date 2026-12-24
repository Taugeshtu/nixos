{ config, pkgs, lib, inputs, ... }:

# Port convention:
# - 8080: Radeon VII hogs (services taking majority of VII VRAM)
# - 8081: Tesla V100 hogs (services taking majority of V100 VRAM)
# - 8082-8085: small fry
{
  systemd.services."model-deepseekv4f-ram_vii" = {
    description = "Llama.cpp Server - DeepSeek V4 Flash Vision (Consultant)";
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
      LimitMEMLOCK = "infinity";
      MemoryMax = "115G";
      ExecStart = "${pkgs.llama-cpp-vulkan}/bin/llama-server " + lib.escapeShellArgs [
        "-m" "/cache/models/dsv4-flash-vision/UD-IQ3_S/DeepSeek-V4-Flash-Vision-Exp-UD-IQ3_S-00001-of-00004.gguf"
        "--mmproj" "/cache/models/dsv4-flash-vision/mmproj-BF16.gguf"
        "--host" "0.0.0.0"
        "--port" "8080"
        "-dev" "Vulkan0"
        "-ngl" "99"
        "-cmoe"
        "-np" "2"
        "-no-kvu"
        "-c" "524288" # 2 slots x 256k context with FP16 cache (total 512k tokens, 14.0GB VRAM, 3.1GB free headroom)
        "-ctk" "f16"
        "-ctv" "f16"
        "-nr"
        "-t" "24"
        "--cpu-range" "0-23"
        "--cpu-strict" "1"
        "--no-warmup"
        "--alias" "deepseek"
      ];
    };
  };

  # RAM + Tesla V100 (VII 100% Free) - MoE in RAM, Attention on V100, 11.3 t/s generation, FP16 KV cache, 512k-1M context
  systemd.services."model-deepseekv4f-ram_v100" = {
    description = "Llama.cpp Server - DeepSeek V4 Flash Vision (RAM + Tesla V100, VII Free)";
    after = [ "network.target" "nvidia-persistenced.service" ];
    wants = [ "nvidia-persistenced.service" ];
    unitConfig = {
      ConditionPathExists = "/cache/models";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      LimitMEMLOCK = "infinity";
      MemoryMax = "115G";
      ExecStart = "${pkgs.llama-cpp-vulkan}/bin/llama-server " + lib.escapeShellArgs [
        "-m" "/cache/models/dsv4-flash-vision/UD-IQ3_S/DeepSeek-V4-Flash-Vision-Exp-UD-IQ3_S-00001-of-00004.gguf"
        "--mmproj" "/cache/models/dsv4-flash-vision/mmproj-BF16.gguf"
        "--host" "0.0.0.0"
        "--port" "8080"
        "-dev" "Vulkan1"
        "-ngl" "99"
        "-cmoe"
        "-c" "524288" # 512k context verified at 11.3 t/s with FP16 cache (1M native 1048576 also verified)
        "-ctk" "f16"
        "-ctv" "f16"
        "-nr"
        "-t" "24"
        "--cpu-range" "0-23"
        "--cpu-strict" "1"
        "--no-warmup"
        "--alias" "deepseek"
      ];
    };
  };

  # Swift-Qwen3.8-27B (NVFP4) sm_70 NInfer Engine - high-throughput workhorse on V100
  systemd.services."model-swift3.8-ninfer" = {
    description = "NInfer Server - Swift-Qwen 3.8 27B NVFP4 (sm_70 Workhorse)";
    after = [ "network.target" "nvidia-persistenced.service" ];
    wants = [ "nvidia-persistenced.service" ];
    unitConfig = {
      ConditionPathExists = "/cache/models/swift-qwen3.8-27b-nvfp4.v2.ninfer";
    };

    serviceConfig = {
      Type = "simple";
      User = "tau";
      Group = "users";
      Restart = "on-failure";
      RestartSec = "10s";
      Environment = [
        "LD_LIBRARY_PATH=/run/opengl-driver/lib"
      ];
      ExecStart = "${inputs.ninfer.packages.${pkgs.system}.ninfer}/bin/ninfer-serve " + lib.escapeShellArgs [
        "/cache/models/swift-qwen3.8-27b-nvfp4.v2.ninfer"
        "--host" "0.0.0.0"
        "--port" "8081"
        "--device" "0"
        "--spec" "mtp"
        "--draft-tokens" "5"
        "--kv-dtype" "int8"
        "--max-context" "262144"
        "--kv-capacity" "auto"
        "--cors"
      ];
    };
  };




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
      ExecStart = "${pkgs.llama-cpp-vulkan}/bin/llama-server " + lib.escapeShellArgs [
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
      ExecStart = "${pkgs.llama-cpp-vulkan}/bin/llama-server " + lib.escapeShellArgs [
        "-m" "/cache/models/qwen4-35b-a3b-unbound/Q4_K_M/Qwen4-35B-A3B-Unbound-Q4_K_M-00001-of-00002.gguf"
        "--mmproj" "/cache/models/qwen4-35b-a3b-unbound/mmproj-BF16.gguf"
        "-md" "/cache/models/qwen4-35b-a3b-unbound/MTP/mtp-Qwen4-35B-A3B-Unbound-Q8_0.gguf"
        "--spec-type" "draft-mtp"
        "--host" "0.0.0.0"
        "--port" "8081"
        "-dev" "Vulkan1"
        "-ngl" "99"
        "-devd" "Vulkan1"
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
      ExecStart = "${pkgs.llama-cpp-vulkan}/bin/llama-server " + lib.escapeShellArgs [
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
      ExecStart = "${pkgs.llama-cpp-vulkan}/bin/llama-server " + lib.escapeShellArgs [
        "-m" "/cache/models/nemochonk-nano-95b-a7b/UD-Q8_K_XL/NemoChonk-Nano-95B-A7B-Preview-UD-Q8_K_XL-00001-of-00002.gguf"
        "--mmproj" "/cache/models/nemochonk-nano-95b-a7b/mmproj-BF16.gguf"
        "-md" "/cache/models/nemochonk-nano-95b-a7b/mtp-NemoChonk-Nano-95B-A7B-Preview-Q8_0.gguf"
        "--spec-type" "draft-mtp"
        "--host" "0.0.0.0"
        "--port" "8081"
        "-dev" "Vulkan1"
        "-ngl" "99"
        "-devd" "Vulkan1"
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
      ExecStart = "${pkgs.llama-cpp-vulkan}/bin/llama-server " + lib.escapeShellArgs [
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
      Environment = [
        "LD_LIBRARY_PATH=/cache/1catrt/build/cpp:/run/opengl-driver/lib"
      ];
      ExecStart = "/cache/1catrt/crates/target/release/onecat " + lib.escapeShellArgs [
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
      Environment = [
        "LD_LIBRARY_PATH=/cache/1catrt/build/cpp:/run/opengl-driver/lib"
      ];
      ExecStart = "/cache/1catrt/crates/target/release/onecat " + lib.escapeShellArgs [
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
