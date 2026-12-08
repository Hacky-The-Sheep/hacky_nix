{
  inputs,
  ...
}:
{
  # No `inputs.nixpkgs.follows` here on purpose: upstream says overriding
  # inputs changes the derivation hash and misses the noctalia cachix cache.
  flake-file.inputs.luciole.url = "github:noctalia-dev/luciole";

  flake.nixosModules.luciole = {
    imports = [ inputs.luciole.nixosModules.default ];

    programs.luciole.enable = true;

    # Required for Trash and remote folders (also set in basic/services.nix).
    services.gvfs.enable = true;

    nix.settings = {
      extra-substituters = [ "https://noctalia.cachix.org" ];
      extra-trusted-public-keys = [
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      ];
    };
  };
}
