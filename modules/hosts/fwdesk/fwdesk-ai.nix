## fwdesk-ai: local LLM inference on fwdesk (Framework Desktop, Strix Halo, 64 GiB unified memory).
## The iGPU (gfx1151) has a 512 MiB VRAM carve-out; models live in GTT, which
## amdgpu.gttsize / ttm.pages_limit (nixos-hardware) raise to 48 GiB.
{
  flake.nixosModules.fwdesk-ai =
    { config, pkgs, ... }:
    let
      # fwdesk's Tailscale address (`tailscale ip -4`); stable for the life of the node.
      tailscaleIP = "100.122.93.27";
    in
    {
      ## Ollama (OpenAI-compatible API on 127.0.0.1:11434/v1)
      ## Serves Inkling 2 Mini only; inkling-2-mini is pulled by ollama-inkling-nodraft.
      services.ollama = {
        enable = true;
        package = pkgs.ollama-vulkan;
        environmentVariables = {
          OLLAMA_IGPU_ENABLE = "1"; # Vulkan build skips iGPUs (the 8060S) by default and falls back to CPU
          OLLAMA_FLASH_ATTENTION = "1";
          OLLAMA_KV_CACHE_TYPE = "q8_0";
          OLLAMA_CONTEXT_LENGTH = "32768";
          OLLAMA_KEEP_ALIVE = "30m";
          OLLAMA_MAX_LOADED_MODELS = "1";
        };
      };

      ## Inkling 2 Mini (26B-A5B, ~19 GB IQ4_NL). Same workaround as work-ai.nix:
      ## the library tag bundles a DFlash speculative-decoding draft that fails to load on
      ## ollama 0.40.18 ("joint_proj.weight has wrong shape"). Build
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

      ## Open WebUI at http://${tailscaleIP}:3000 (Tailscale) and http://10.0.0.56:3000 (LAN).
      ## Listens on all addresses; the firewall only opens 3000 on the wired LAN interface
      ## (tailscale0 is already trusted). Keep sign-ups disabled: anyone on the LAN sees the login.
      services.open-webui = {
        enable = true;
        host = "0.0.0.0";
        port = 3000;
        environment = {
          WEBUI_URL = "http://${tailscaleIP}:3000";
          OLLAMA_BASE_URL = "http://127.0.0.1:11434";
          ANONYMIZED_TELEMETRY = "False";
          DO_NOT_TRACK = "True";
          SCARF_NO_ANALYTICS = "True";
        };
      };
      networking.firewall.interfaces.enp191s0.allowedTCPPorts = [ 3000 ];
      # Start after Tailscale; ip_nonlocal_bind lets it bind even if the address isn't up yet.
      systemd.services.open-webui = {
        after = [ "tailscaled.service" ];
        wants = [ "tailscaled.service" ];
      };
      boot.kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;

      ## opencode: layer the Ollama provider/model over the shared config
      environment.sessionVariables.OPENCODE_CONFIG = "/home/hacky/hacky_nix/config/opencode/fwdesk.json";

      environment.systemPackages = with pkgs; [
        amdgpu_top
        nvtop
      ];
    };
}
