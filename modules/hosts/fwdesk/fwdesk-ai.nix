## fwdesk-ai: local LLM inference on fwdesk (Framework Desktop, Strix Halo, 64 GiB unified memory).
## The iGPU (gfx1151) has a 512 MiB VRAM carve-out; models live in GTT, which
## amdgpu.gttsize / ttm.pages_limit (nixos-hardware) raise to 48 GiB.
{
  flake.nixosModules.fwdesk-ai =
    { pkgs, ... }:
    let
      # fwdesk's Tailscale address (`tailscale ip -4`); stable for the life of the node.
      tailscaleIP = "100.122.93.27";
    in
    {
      ## Ollama (OpenAI-compatible API on 127.0.0.1:11434/v1)
      ## Serves Gemma 4 26B-A4B (MoE, ~4B active, vision). Planned: switch to qwen4:35b-a3b
      ## once nixpkgs ships ollama >= 0.40.21 (0.40.18 refuses it).
      services.ollama = {
        enable = true;
        package = pkgs.ollama-vulkan;
        loadModels = [ "gemma4:26b" ]; # pulled on service start
        environmentVariables = {
          OLLAMA_IGPU_ENABLE = "1"; # Vulkan build skips iGPUs (the 8060S) by default and falls back to CPU
          OLLAMA_FLASH_ATTENTION = "1";
          OLLAMA_KV_CACHE_TYPE = "q8_0";
          OLLAMA_CONTEXT_LENGTH = "32768";
          OLLAMA_KEEP_ALIVE = "30m";
          OLLAMA_MAX_LOADED_MODELS = "1";
        };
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
