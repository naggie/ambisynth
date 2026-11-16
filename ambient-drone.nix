# Generative ambient drone (ambient-drone.scd), run with sclang until Ctrl+C.
# nixpkgs' supercollider is linux-only (meta.platforms, stable and unstable),
# so on darwin sclang comes from the official app bundle instead.
{
  _7zz,
  fetchurl,
  lib,
  makeWrapper,
  pipewire,
  stdenvNoCC,
  supercollider,
}:

let
  supercolliderApp = stdenvNoCC.mkDerivation rec {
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
    # leave the signed bundle untouched: stripping or patching breaks its
    # code signature
    dontFixup = true;
  };
in
stdenvNoCC.mkDerivation {
  pname = "ambient-drone";
  version = "1";
  src = ./ambient-drone.scd;
  dontUnpack = true;
  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    install -Dm644 $src $out/share/ambient-drone/ambient-drone.scd
  ''
  + (
    if stdenvNoCC.isDarwin then
      # plays through CoreAudio's default output. No QT_QPA_PLATFORM: the
      # bundle ships only the cocoa platform plugin
      ''
        makeWrapper ${supercolliderApp}/Applications/SuperCollider.app/Contents/MacOS/sclang $out/bin/ambient-drone \
          --add-flags $out/share/ambient-drone/ambient-drone.scd
      ''
    else
      # scsynth talks JACK; pw-jack points it at PipeWire. sclang is a Qt
      # build, offscreen lets it start without a display (SSH, tty). sclang
      # boots scsynth from PATH ("exec: scsynth: not found" without it); the
      # darwin bundle finds its own
      ''
        makeWrapper ${pipewire.jack}/bin/pw-jack $out/bin/ambient-drone \
          --set QT_QPA_PLATFORM offscreen \
          --prefix PATH : ${supercollider}/bin \
          --add-flags "${supercollider}/bin/sclang $out/share/ambient-drone/ambient-drone.scd"
      ''
  );
  meta.platforms = lib.platforms.linux ++ lib.platforms.darwin;
}
