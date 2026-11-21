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

  # Holds the drone at full dread while running (a deck key on orcbrute). A
  # set-dread holds for a minute, so it is resent every 30 s; on stop the
  # trap sets it back to 0 instead of waiting for the hold to lapse. Bound to
  # the drone: starting this starts it, stopping it stops this first (After=
  # reverses on stop, so the reset reaches a live drone).
  systemd.user.services.ambisynth-dread = {
    description = "ambisynth drone held at full dread";
    bindsTo = [ "ambisynth-drone.service" ];
    after = [ "ambisynth-drone.service" ];
    unitConfig.ConditionUser = "naggie";
    serviceConfig.ExecStart = pkgs.writeShellScript "ambisynth-dread" ''
      set -e
      # an untrapped SIGTERM kills bash without running the EXIT trap
      trap 'exit 0' TERM
      trap '${ambisynth}/bin/ambisynth-drone-interactive set-dread 0' EXIT
      while true; do
        ${ambisynth}/bin/ambisynth-drone-interactive set-dread 1
        # bash runs traps only between commands; wait returns on a signal,
        # a foreground sleep would delay the reset up to 30 s
        sleep 30 &
        wait $!
      done
    '';
  };
}
