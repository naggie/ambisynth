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
      # wireplumber running is not a sink existing (see dotfiles'
      # lib/startup-jingle.nix):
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

  # Holds the drone at full dread while running (a deck key on orcbrute).
  # set-dread is resent every second: a drone started alongside this (or
  # restarted) ignores OSC until sclang is up, and would otherwise sit at its
  # default until the next resend. On stop the trap sets it back to 0 instead
  # of waiting for the hold to lapse. Bound to the drone: starting this starts
  # it, stopping it stops this first (After= reverses on stop, so the reset
  # reaches a live drone).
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
        sleep 1
      done
    '';
  };

  # Plays an event for each journal entry at warning or worse, its syslog
  # priority mapped to a Python logging level (Peep's events, see
  # ambisynth.nix). Follows every journal naggie can read (system and user,
  # via systemd-journal). Bound to the drone like ambisynth-dread (a deck key
  # on orcbrute).
  systemd.user.services.ambisynth-journal = {
    description = "ambisynth sounds for journal warnings and errors";
    bindsTo = [ "ambisynth-drone.service" ];
    after = [ "ambisynth-drone.service" ];
    wants = [ "ambisynth-failed.service" ];
    unitConfig.ConditionUser = "naggie";
    serviceConfig.ExecStart = pkgs.writeShellScript "ambisynth-journal" ''
      set -eo pipefail
      # --lines=0: new entries only, not a burst of the backlog on start
      ${pkgs.systemd}/bin/journalctl --follow --lines=0 --priority=warning \
          --output=json --output-fields=PRIORITY |
          ${pkgs.jq}/bin/jq --unbuffered -r .PRIORITY |
          while read -r priority; do
              case $priority in
              0 | 1 | 2) level=critical ;; # emerg, alert, crit
              3) level=error ;; # err
              4) level=warning ;; # warning
              esac
              ${ambisynth}/bin/ambisynth-drone-interactive play-sound "$level"
          done
    '';
  };

  # Holds the drone at full dread while any unit, system or user, has failed.
  # Polled: set-dread holds for a minute, so it is resent anyway. Once none
  # has failed it sets dread back to 0 rather than waiting out the hold; with
  # ambisynth-dread also running, that resends 1 within a second. Started
  # with ambisynth-journal and stopped with it (and so with the drone).
  systemd.user.services.ambisynth-failed = {
    description = "ambisynth drone at full dread while units have failed";
    bindsTo = [ "ambisynth-journal.service" ];
    after = [ "ambisynth-journal.service" ];
    unitConfig.ConditionUser = "naggie";
    serviceConfig.ExecStart = pkgs.writeShellScript "ambisynth-failed" ''
      set -e
      failed=0
      trap 'exit 0' TERM
      trap '[ $failed = 0 ] || ${ambisynth}/bin/ambisynth-drone-interactive set-dread 0' EXIT
      while true; do
          system=$(${pkgs.coreutils}/bin/timeout 10 ${pkgs.systemd}/bin/systemctl --failed --no-legend --plain)
          user=$(${pkgs.coreutils}/bin/timeout 10 ${pkgs.systemd}/bin/systemctl --user --failed --no-legend --plain)
          if [ -n "$system$user" ]; then
              failed=1
              ${ambisynth}/bin/ambisynth-drone-interactive set-dread 1
          elif [ $failed = 1 ]; then
              failed=0
              ${ambisynth}/bin/ambisynth-drone-interactive set-dread 0
          fi
          sleep 5
      done
    '';
  };
}
