# ambisynth-drone-interactive as a user service, playing for as long as
# naggie's desktop session runs. Other ambisynth players started by hand stop
# it (they share scsynth's port), and it stays stopped until the next login or
# `systemctl --user start ambisynth-drone`. set-dread and play-sound reach it
# as usual.
{ pkgs, ... }:
let
  ambisynth = pkgs.callPackage ./ambisynth.nix { };
in
{
  systemd.user.services.ambisynth-drone = {
    description = "ambisynth interactive drone";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    wants = [ "wireplumber.service" ];
    after = [ "wireplumber.service" ];
    # user units are installed for every user; tania's session stays quiet
    unitConfig.ConditionUser = "naggie";
    serviceConfig = {
      # wireplumber running is not a sink existing (see startup-jingle.nix):
      # wpctl exits non-zero until there is a default sink
      ExecStartPre = pkgs.writeShellScript "wait-for-sink" ''
        until ${pkgs.wireplumber}/bin/wpctl inspect @DEFAULT_AUDIO_SINK@ >/dev/null 2>&1; do
          sleep 0.2
        done
      '';
      TimeoutStartSec = 30;
      ExecStart = "${ambisynth}/bin/ambisynth-drone-interactive";
      # SIGTERM fades out over ~2.5 s before scsynth quits
      TimeoutStopSec = 10;
      Restart = "on-failure";
      RestartSec = 10;
    };
  };
}
