# The official SuperCollider macOS app bundle. nixpkgs' supercollider is
# linux-only (meta.platforms, stable and unstable), so the darwin builds of
# ambisynth-drone and ambisynth-drone-interactive (ambisynth/) take sclang
# from here.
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
