# What meloetta does when nobody is at it, in place of sleeping (forbidden
# in ./configuration.nix: a suspend freezes the devbox guest and cuts off
# ssh and xrdp). Plasma's usual idle steps stay: the screen locks after
# 5 minutes and the monitors turn off after 10 (1 once locked). On top:
#
#   - The case LEDs (the board's Polychrome headers, through OpenRGB) drop
#     from the board's own rainbow to a dim teal while the screen is locked,
#     and come back on unlock.
#   - The power button locks the screen, where Plasma's default offers to
#     shut down. Pressed while away, it wakes the monitors to the unlock
#     prompt, like waking from sleep; pressed at the desk, it locks up and
#     puts the case to sleep-dim on the way out.
{ lib, pkgs, ... }:

let
  # As `openrgb --list-devices` names it. Picked by name, not index: the
  # index shifts with the wireless mouse's receiver.
  board = "ASRock X870 Riptide WiFi";

  # Catppuccin Macchiato teal (#8bd5ca, fleet.theme.accent) at ~15 %.
  awayColor = "15201E";

  caseLights = pkgs.writeShellApplication {
    name = "case-lights";
    runtimeInputs = [
      pkgs.dbus
      pkgs.openrgb
    ];
    text = ''
      # Changes stay in the controller's RAM, never its flash: a power cycle
      # brings back the board's saved mode (rainbow).
      lights() {
        openrgb --noautoconnect -d "${board}" "$@" >/dev/null 2>&1 ||
          echo "case-lights: openrgb $* failed" >&2
      }
      away() { lights -m static -c ${awayColor}; }
      back() { lights -m rainbow; }

      case "''${1:-watch}" in
        away) away ;;
        back) back ;;
        watch)
          # kscreenlocker sends ActiveChanged on two object paths, so only
          # act on a change of state. The signal's argument arrives on its
          # own line, as "   boolean true".
          state=
          dbus-monitor --session \
            "type='signal',interface='org.freedesktop.ScreenSaver',member='ActiveChanged'" |
            while read -r type value; do
              [ "$type" = boolean ] && [ "$value" != "$state" ] || continue
              state=$value
              if [ "$value" = true ]; then away; else back; fi
            done
          ;;
        *)
          echo "usage: case-lights [watch|away|back]" >&2
          exit 2
          ;;
      esac
    '';
  };
in
{
  programs.plasma.powerdevil.AC = {
    # Also unavailable system-wide; this keeps Plasma's power settings
    # showing what actually happens.
    autoSuspend.action = "nothing";
    powerButtonAction = "lockScreen";
  };

  home.packages = [ caseLights ];

  # Tied to the local Plasma session, not graphical-session.target, which
  # an xrdp session of the same user can also start and stop.
  systemd.user.services.case-lights = {
    Unit = {
      Description = "Dim the case LEDs while the screen is locked";
      PartOf = [ "plasma-workspace.target" ];
      After = [ "plasma-workspace.target" ];
    };
    Service = {
      ExecStart = "${lib.getExe caseLights} watch";
      # Never leave the case dim after the session ends.
      ExecStopPost = "${lib.getExe caseLights} back";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "plasma-workspace.target" ];
  };
}
