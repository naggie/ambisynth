# Copyright (C) 2026 Cal Bryant
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

{
  description = "ambisynth: generative ambient drone, its sound events and visualiser";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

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
