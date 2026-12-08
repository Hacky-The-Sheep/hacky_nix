{
  inputs,
  self,
  lib,
  ...
}:
{
  flake-file.inputs.home-manager = {
    url = lib.mkDefault "github:nix-community/home-manager";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  imports = [
    inputs.home-manager.flakeModules.home-manager
  ];

  flake = {
    nixosConfigurations.fwdesk = inputs.nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = with self.nixosModules; [
        fwdesk
        fwdesk-ai

        ## Basic
        ai
        audio
        basic
        bluetooth
        desktop
        openseas
        printers
        networking
        nix
        services
        udev
        users

        ## Flakes
        catppuccin
        hyprland
        nixos-hardware-fwDesk
        noctalia
        luciole

        ## Fun
        content-creation

        ## Gaming
        amd

        ## Programming
        formatters
      ];
    };

    ## Device specific packages that don't "fit" in a module
    nixosModules.fwdesk =
      { pkgs, lib, ... }:
      let
        fwTool = "${pkgs.framework-tool}/bin/framework_tool";

        # Catppuccin Mocha accents, looped around the fan's 8 LEDs.
        fanColors = [
          "0xcba6f7" # mauve
          "0xf5c2e7" # pink
          "0xf38ba8" # red
          "0xfab387" # peach
          "0xf9e2af" # yellow
          "0xa6e3a1" # green
          "0x94e2d5" # teal
          "0x89b4fa" # blue
        ];

        # 25% duty bypasses the EC fan curve, so revert to auto if the APU gets
        # hot, then re-pin once it has cooled (10 C hysteresis).
        fanGuard = pkgs.writeShellScript "framework-fan-guard" ''
          set -eu
          state=/run/framework-fan-guard.state
          hot=90
          cool=82

          tctl=
          for h in /sys/class/hwmon/hwmon*; do
            if [ "$(cat "$h/name" 2>/dev/null || true)" = "k10temp" ]; then
              tctl=$(cat "$h/temp1_input")
              break
            fi
          done
          [ -n "$tctl" ] || exit 0

          mode=$(cat "$state" 2>/dev/null || echo pinned)
          t=$((tctl / 1000))

          if [ "$t" -ge "$hot" ] && [ "$mode" = pinned ]; then
            ${fwTool} --autofanctrl
            echo auto > "$state"
          elif [ "$t" -le "$cool" ] && [ "$mode" = auto ]; then
            ${fwTool} --fansetduty 25
            echo pinned > "$state"
          fi
        '';
      in
      {
        environment.systemPackages = with pkgs; [
          # gcr
          framework-tool
          pandoc
          qFlipper
        ];

        ## Hostname
        networking.hostName = "fwdesk";

        # Fan light + fixed 25% duty. The EC forgets both across a power cycle,
        # so re-apply them on every boot.
        systemd.services.framework-fan-setup = {
          description = "Set Framework Desktop fan lighting and duty";
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            ${fwTool} --rgbkbd 0 ${lib.concatStringsSep " " fanColors}
            ${fwTool} --fansetduty 25
          '';
        };

        # The EC drops manual duty on resume as well.
        powerManagement.resumeCommands = ''
          ${fwTool} --fansetduty 25
        '';

        # Thermal guard: hand the fans back to the EC above 90 C, re-pin at
        # 25% once below 82 C.
        systemd.services.framework-fan-guard = {
          description = "Framework Desktop fan thermal guard";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = fanGuard;
          };
        };

        systemd.timers.framework-fan-guard = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "30s";
            OnUnitActiveSec = "20s";
          };
        };

        imports = [
          inputs.home-manager.nixosModules.default
        ];

        home-manager.users.hacky = {
          imports = (
            with self.homeModules;
            [

              # HM Modules
              base
              # work
              # desktop
              general
              # ssh
            ]
          );
          # ++ [
          #   inputs.catppuccin.homeModules.catppuccin
          # ];

          # catppuccin = {
          #   enable = true;
          #   accent = "peach";
          #   flavor = "mocha";
          # };

        };

        home-manager.backupFileExtension = "backup";
      };
  };
}
