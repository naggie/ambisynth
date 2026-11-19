# ambisynth-drone-interactive as a user service, off by default: start it
# with `systemctl --user start ambisynth-drone`, and it stops with naggie's
# desktop session. Other ambisynth players started by hand stop it (they
# share scsynth's port). The set-* and play-sound subcommands reach it as
# usual.
{ pkgs, ... }:
let
  ambisynth = pkgs.callPackage ./ambisynth.nix { };
in
{
  systemd.user.services.ambisynth-drone = {
    description = "ambisynth interactive drone";
    partOf = [ "graphical-session.target" ];
    wants = [ "wireplumber.service" ];
    after = [ "wireplumber.service" ];
    # user units are installed for every user; only naggie's runs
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
      # SIGTERM fades out over ~2.5 s before scsynth quits. Only the script
      # gets it: the default KillMode (control-group) also sends SIGTERM to
      # sclang and scsynth, which quit at once and cut the sound before the
      # script's trap can fade it. mixed leaves them to the script, and
      # SIGKILLs whatever is left at the timeout
      KillMode = "mixed";
      TimeoutStopSec = 10;
      Restart = "on-failure";
      RestartSec = 10;
    };
  };
}
