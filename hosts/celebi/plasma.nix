# celebi's Plasma layout: a thin top bar for status, an auto-hiding floating
# celebi's Plasma layout on the shared glass desktop (common/desktop): a thin
# top bar with the desktop pager, an auto-hiding floating dock, vicinae on
# Meta, four named desktops with the remote sessions on their own, and
# lighter glass on battery. Catppuccin Macchiato (mauve) comes from the
# host's fleet.theme.accent.
{ lib, ... }:

let
  panels = import ../../common/desktop/panels.nix { inherit lib; };

  # Desktops 2 and 3 are where the remote sessions live; see the Remmina
  # window rules below.
  desktops = [
    "local"
    "devbox"
    "meloetta"
    "scratch"
  ];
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
      virtualDesktops = builtins.length desktops;
      panels = [
        (panels.topBar {
          pager = true;
          # Both are covered by the tailnet menu (Trayscale via "Exit nodes
          # & settings…", Remmina via quick connect); they stay reachable in
          # the tray overflow. Easy Effects runs the mic chain in the
          # background and rarely needs touching.
          trayHidden = [
            "dev.deedles.Trayscale"
            "remmina-icon"
            "Easy Effects"
          ];
          trayExtra = [
            "org.kde.plasma.clipboard"
            "org.kde.plasma.notifications"
            "org.kde.plasma.cameraindicator"
            "org.kde.plasma.manage-inputmethod"
            "org.kde.plasma.devicenotifier"
            "org.kde.plasma.mediacontroller"
            "org.kde.plasma.volume"
            "org.kde.plasma.battery"
            "org.kde.plasma.printmanager"
            "org.kde.plasma.networkmanagement"
            "org.kde.plasma.brightness"
            "org.kde.kscreen"
            "org.kde.plasma.keyboardindicator"
            "org.kde.plasma.bluetooth"
            "org.kde.plasma.keyboardlayout"
          ];
        })
        (panels.dock {
          launchers = [
            "preferred://browser"
            "preferred://filemanager"
            "file:///etc/profiles/per-user/chris/share/applications/kitty.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/obsidian.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/org.remmina.Remmina.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/spotify.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/discord.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/element-desktop.desktop"
            "file:///etc/profiles/per-user/chris/share/applications/org.telegram.desktop.desktop"
          ];
        })
      ];
    })
  ];

  fleet.desktop = {
    wallpaper = "${./wallpaper.png}";
    launcherKeys = [
      "Meta"
      "Meta+Space"
    ];
    glass.batteryProfiles = true;
    # `desktop` matches the Remmina window rules below; 0 stays put.
    # `tailnet = false` for hosts reached through a subnet route, which have
    # no tailscale status of their own.
    tailnetMenu.remotes = [
      {
        name = "devbox";
        host = "devbox";
        profile = "devbox.remmina";
        port = 3389;
        desktop = 2;
        icon = "computer";
        tailnet = true;
      }
      {
        name = "meloetta";
        host = "meloetta";
        profile = "meloetta.remmina";
        port = 3389;
        desktop = 3;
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

  programs.plasma = {
    kwin.virtualDesktops.names = desktops;

    # Ctrl+N jumps straight to desktop N (Ctrl+F-keys kept as well).
    shortcuts.kwin = builtins.listToAttrs (
      builtins.genList
        (
          i:
          let
            n = toString (i + 1);
          in
          {
            name = "Switch to Desktop ${n}";
            value = [
              "Ctrl+${n}"
              "Ctrl+F${n}"
            ];
          }
        )
        (builtins.length desktops)
    ) // {
      # Snap with Meta+arrows; leave Ctrl+Shift+Left/Right for kitty tabs
      # and word selection in other applications.
      "Window Quick Tile Left" = [ "Meta+Left" ];
      "Window Quick Tile Right" = [ "Meta+Right" ];
    };

    # Remote sessions open on their own desktop.
    window-rules = [
      {
        description = "Remmina: devbox on its desktop";
        match = {
          window-class = {
            value = "org.remmina.Remmina";
            type = "exact";
          };
          title = {
            value = "devbox";
            type = "substring";
          };
        };
        apply.desktops = {
          value = "Desktop_2";
          apply = "initially";
        };
      }
      {
        description = "Remmina: meloetta on its desktop";
        match = {
          window-class = {
            value = "org.remmina.Remmina";
            type = "exact";
          };
          title = {
            value = "meloetta";
            type = "substring";
          };
        };
        apply.desktops = {
          value = "Desktop_3";
          apply = "initially";
        };
      }
    ];
  };
}
