## work-ai: local LLM inference on workWork (RX 7900 XTX 24 GiB + ~125 GiB RAM).
## The Radeon 610M iGPU (gfx1036) is hidden from ROCm; only the 7900 XTX (gfx1100) is used.
{
  flake.nixosModules.work-ai =
    { config, pkgs, ... }:
    let
      # RX 7900 XTX, from `rocminfo`. A UUID survives device re-ordering, unlike an index.
      dGPU = "GPU-137dfe0dc78b66d2";
      # workWork's Tailscale address (`tailscale ip -4`); stable for the life of the node.
      tailscaleIP = "100.93.99.7";
    in
    {
      ## Ollama (OpenAI-compatible API on 127.0.0.1:11434/v1)
      services.ollama = {
        enable = true;
        package = pkgs.ollama-rocm;
        # Pulled on service start. Qwen3 and Inkling are MoE at ~19-20 GB Q4 and fit in VRAM with 32k
        # context; only one fits at a time, so switching models reloads.
        # inkling-2-mini is pulled by ollama-inkling-nodraft below.
        loadModels = [ "qwen3:30b-a3b" ];
        environmentVariables = {
          ROCR_VISIBLE_DEVICES = dGPU;
          OLLAMA_FLASH_ATTENTION = "1";
          OLLAMA_KV_CACHE_TYPE = "q8_0";
          OLLAMA_CONTEXT_LENGTH = "32768";
          OLLAMA_KEEP_ALIVE = "30m";
          OLLAMA_MAX_LOADED_MODELS = "2";
        };
      };

      ## Inkling 2 Mini (26B-A5B, ~20 GB IQ4_NL; needs ollama >= 0.40.18 on Linux).
      ## The library tag bundles a DFlash speculative-decoding draft that fails to load on
      ## ollama 0.40.18 ROCm ("joint_proj.weight has wrong shape"). Build
      ## `inkling-2-mini-nodraft` from the same weights + vision projector, minus the draft.
      ## Re-run after an ollama update: `sudo systemctl restart ollama-inkling-nodraft`.
      systemd.services.ollama-inkling-nodraft = {
        description = "Create inkling-2-mini-nodraft in Ollama";
        after = [ "ollama.service" "network-online.target" ];
        wants = [ "network-online.target" ];
        requires = [ "ollama.service" ];
        wantedBy = [ "multi-user.target" ];
        environment.OLLAMA_HOST = "127.0.0.1:11434";
        path = [ config.services.ollama.package pkgs.curl pkgs.gnugrep pkgs.gnused pkgs.coreutils ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          DynamicUser = true;
          Restart = "on-failure";
          RestartSec = 30;
        };
        script = ''
          until curl -sf http://$OLLAMA_HOST/api/version >/dev/null; do sleep 1; done
          ollama pull inkling-2-mini
          mapfile -t blobs < <(ollama show --modelfile inkling-2-mini | sed -n 's|^FROM .*/sha256-\([0-9a-f]\{64\}\)$|\1|p')
          [ "''${#blobs[@]}" -eq 2 ] || { echo "expected model + projector, got: ''${blobs[*]}" >&2; exit 1; }
          curl -sf http://$OLLAMA_HOST/api/create -d @- <<EOF
          {"model":"inkling-2-mini-nodraft","stream":false,
           "files":{"model.gguf":"sha256:''${blobs[0]}","mmproj.gguf":"sha256:''${blobs[1]}"},
           "template":"{{ .Prompt }}","renderer":"inkling2","parser":"inkling2"}
          EOF
        '';
      };

      ## llama.cpp server for big MoE models with experts offloaded to system RAM
      ## (gpt-oss-120b, GLM-4.5-Air, Qwen3-235B-A22B at IQ3).
      ## Currently: Qwen4-35B-A3B Q4_K_M (ggml-org GGUF; shard 1 loads the rest).
      services.llama-cpp = {
        enable = true;
        # gfx1100-only build: far faster to compile than all ROCm targets.
        # Alternative worth benchmarking: pkgs.llama-cpp.override { vulkanSupport = true; }
        # Pinned to v1.1.1 for Qwen4 support (ggml-org/llama.cpp#33626); drop the
        # overrideAttrs once nixpkgs ships >= 1.1.1.
        package =
          (pkgs.llama-cpp.override {
            rocmSupport = true;
            rocmGpuTargets = [ "gfx1100" ];
          }).overrideAttrs
            (old: {
              version = "1.1.1";
              src = old.src.override {
                tag = "v1.1.1";
                hash = "sha256-TbaztJwADE4M3BsdAQ/tz44UuzHWDRU6uWZWInzjgLw=";
              };
              # Built-in web UI's npm lockfile changed in 1.1.1.
              npmDepsHash = "sha256-ogXf1Ay3TnCLbkMcXVHdZhxL3PzJdlMT+RyXpcy/Qrw=";
            });
        settings = {
          model = "/var/lib/models/Qwen4-35B-A3B/Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf";
          mmproj = "/var/lib/models/Qwen4-35B-A3B/mmproj-Qwen4-35B-A3B-Q8_0.gguf";
          port = 8080;
          n-gpu-layers = 999;
          # ~3.8B active; the 20B n-gram table stays on disk (lazy-mode auto).
          # Lower toward 0 while it still fits in 24 GiB VRAM (watch `amdgpu_top`).
          n-cpu-moe = 8;
          ctx-size = 65536;
          flash-attn = "on";
          cache-type-k = "q8_0";
          cache-type-v = "q8_0";
          threads = 12; # physical cores; CPU side is memory-bandwidth bound
        };
      };
      systemd.services.llama-cpp.environment.ROCR_VISIBLE_DEVICES = dGPU;

      ## Open WebUI, reachable only over Tailscale at http://${tailscaleIP}:3000
      ## Backends: Ollama, plus llama-cpp's OpenAI-compatible API (used once that service is enabled).
      services.open-webui = {
        enable = true;
        host = tailscaleIP;
        port = 3000; # 8080 is taken by llama-cpp
        environment = {
          WEBUI_URL = "http://${tailscaleIP}:3000";
          OLLAMA_BASE_URL = "http://127.0.0.1:11434";
          OPENAI_API_BASE_URL = "http://127.0.0.1:8080/v1";
          ANONYMIZED_TELEMETRY = "False";
          DO_NOT_TRACK = "True";
          SCARF_NO_ANALYTICS = "True";
          # Automations validate RRULEs in an anyio to_process worker, which runs the bare
          # interpreter without the Nix wrapper's sys.path; give it open_webui + its deps.
          PYTHONPATH =
            let
              owui = config.services.open-webui.package;
            in
            # makePythonPath drops owui itself (an application, not a python module), so add it by hand.
            "${owui}/${pkgs.python3.sitePackages}:"
            + pkgs.python3Packages.makePythonPath owui.propagatedBuildInputs;
        };
      };
      # Start after Tailscale; ip_nonlocal_bind lets it bind even if the address isn't up yet.
      systemd.services.open-webui = {
        after = [ "tailscaled.service" ];
        wants = [ "tailscaled.service" ];
      };
      boot.kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;

      ## GPU control (power limit, compute profile, undervolt): `lact gui`
      services.lact.enable = true;

      ## Keep model weights in RAM instead of swapping them out
      boot.kernel.sysctl."vm.swappiness" = 10;

      ## opencode: layer the Ollama provider/model over the shared config
      environment.sessionVariables.OPENCODE_CONFIG = "/home/hacky/hacky_nix/config/opencode/work.json";

      environment.systemPackages = with pkgs; [
        amdgpu_top
        nvtop
        rocmPackages.rocm-smi
      ];
    };
}
