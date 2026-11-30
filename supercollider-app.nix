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
#
# The official SuperCollider macOS app bundle. nixpkgs' supercollider is
# linux-only (meta.platforms, stable and unstable), so the darwin builds of
# the ambisynth commands (ambisynth.nix) take sclang from here.
{
  _7zz,
  fetchurl,
  stdenvNoCC,
}:

stdenvNoCC.mkDerivation rec {
  pname = "supercollider-app";
  version = "3.14.1";
  src = fetchurl {
    url = "https://github.com/supercollider/supercollider/releases/download/Version-${version}/SuperCollider-${version}-macOS-universal.dmg";
    hash = "sha256-7SZLMnUtJ/yG5QbdCn6zbefBnrznPD/fLtVRT4xz8C4=";
  };
  nativeBuildInputs = [ _7zz ];
  unpackPhase = ''
    7zz x -bso0 -bsp0 $src
  '';
  installPhase = ''
    mkdir -p $out/Applications
    cp -R SuperCollider/SuperCollider.app $out/Applications/
  '';
  # leave the signed bundle untouched: stripping or patching breaks its code
  # signature
  dontFixup = true;
}
