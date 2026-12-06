{
  flake.nixosModules.ai =
    { pkgs, ... }:
    {
      environment.systemPackages = with pkgs; [
        claude-code
        opencode
        opencode-desktop
        ollama-rocm
      ];
    };
}
