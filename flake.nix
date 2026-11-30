{
  description = "ambisynth: generative ambient drone, its sound events and visualiser";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      # the commands, see ambisynth.nix
      packages = forAll (pkgs: {
        default = pkgs.callPackage ./ambisynth.nix { };
      });

      # `nix develop` for the Makefile: the commands as built from this
      # checkout (re-enter after editing to pick changes up) and make
      devShells = forAll (pkgs: {
        default = pkgs.mkShell {
          packages = [
            self.packages.${pkgs.stdenv.hostPlatform.system}.default
            pkgs.gnumake
          ];
        };
      });

      # the interactive drone as a user service, with its dread and journal
      # companions; builds against the importing host's nixpkgs
      nixosModules.default = ./service.nix;
    };
}
