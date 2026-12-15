# meloetta's Plasma layout (carried over from rowlett) on the shared glass
# desktop (common/desktop), in Catppuccin Macchiato teal (fleet.theme.accent,
# the Miku one): a top bar and an auto-hiding dock on the main 1440p screen,
# one desktop (the screen is big enough not to need more), and vicinae on
# Ctrl+Space. Wallpapers come from ~/Pictures/Wallpapers/current
# (fleet.desktop.wallpaperDir): landscape.png on the main screen and the lock
# screen, portrait.png on the rotated one.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  panels = import ../../common/desktop/panels.nix { inherit lib; };

  # Launches each app in its own app-<program>@<random>.service, like
  # Plasma's own launches, so the Firefox memory cap in configuration.nix
  # also covers Firefox started from vicinae.
  appUnit = pkgs.writeShellApplication {
    name = "app-unit";
    runtimeInputs = [
      pkgs.systemd
      pkgs.coreutils
    ];
    text = builtins.readFile ./app-unit.sh;
  };

  # DP-2, the 1440p main screen; the other monitor gets no panels.
  mainScreen = 0;
in
{
  imports = [
    ../../common/desktop
    (import ../../common/plasma.nix {
      extraFavorites = [
        "chatgpt"
        "com.anthropic.Claude"
      ];
      launchers = [ ];
      virtualDesktops = 1;
      # The physical Win key sits where Ctrl is expected (and vice versa),
      # so Ctrl+Space below is pressed as Win+Space.
      keyboardOptions = [ "ctrl:swap_lwin_lctl" ];
      panels = [
        (panels.topBar {
          screen = mainScreen;
          # Both are covered by the tailnet menu (Trayscale's own settings,
          # Remmina via quick connect); they stay reachable in the tray
          # overflow.
          trayHidden = [
            "dev.deedles.Trayscale"
            "remmina-icon"
          ];
          # celebi's tray minus the laptop bits (battery, brightness), plus
          # Night Light.
          trayExtra = [
            "org.kde.plasma.clipboard"
            "org.kde.plasma.notifications"
            "org.kde.plasma.cameraindicator"
            "org.kde.plasma.manage-inputmethod"
            "org.kde.plasma.devicenotifier"
            "org.kde.plasma.mediacontroller"
            "org.kde.plasma.volume"
            "org.kde.plasma.printmanager"
            "org.kde.plasma.networkmanagement"
            "org.kde.kscreen"
            "org.kde.plasma.keyboardindicator"
            "org.kde.plasma.bluetooth"
            "org.kde.plasma.keyboardlayout"
            "org.kde.plasma.nightcolorcontrol"
          ];
        })
        (panels.dock {
          screen = mainScreen;
          launchers = [
            "preferred://browser"
            "preferred://filemanager"
            "file:///etc/profiles/per-user/chris/share/applications/kitty.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/code.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/spotify.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/discord.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/element-desktop.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/org.telegram.desktop.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/slack.desktop"
          ];
        })
      ];
    })
  ];

  programs.vicinae.settings.providers.applications.preferences.launchPrefix = lib.getExe appUnit;

  fleet.desktop = {
    # wallpaper is the default, wallpaperDir/landscape.png. The left screen
    # is rotated (1080x1920), so it gets its own.
    portraitWallpaper = "${config.fleet.desktop.wallpaperDir}/portrait.png";
    # No bare Meta tap: with the swapped keys that's the left Ctrl.
    launcherKeys = [ "Ctrl+Space" ];
    # Set apart from Restart…/Shut Down…, since it takes devbox down until
    # someone boots NixOS again (./windows-boot).
    systemMenu.extraEntries = [
      null
      {
        text = "Restart to Windows…";
        icon = "distributor-logo-windows";
        cmd = "restart-to-windows";
      }
    ];
    # meloetta is reached over tailscale (ssh, xrdp), so no on/off switch or
    # exit nodes on its desktop.
    tailnetMenu.controls = false;
    # One desktop, so sessions open where you are (desktop = 0).
    tailnetMenu.remotes = [
      {
        name = "devbox";
        host = "devbox";
        profile = "devbox.remmina";
        port = 3389;
        desktop = 0;
        icon = "computer";
        tailnet = true;
      }
      {
        name = "mac-studio";
        host = "mac-studio";
        profile = "mac-studio.remmina";
        port = 5900;
        desktop = 0;
        icon = "computer-apple";
        tailnet = false;
      }
    ];
  };
}
