# The glass Plasma desktop, home-manager half (celebi, rowlett): Catppuccin
# Macchiato in the host's accent (fleet.theme.accent) with frosted
# translucency, vicinae as the launcher, and the system and tailnet menus for
# the top bar. Each host lays out its own panels with ./panels.nix. The system
# half (login, effects, fonts) is ./nixos.nix.
{ lib, ... }:

let
  inherit (lib) mkOption types;
in
{
  imports = [
    ./system-menu.nix
    ./tailnet-menu.nix
    ./obsidian-launcher.nix
    ./remmina.nix
    ./theme.nix
  ];

  options.fleet.desktop = {
    wallpaper = mkOption {
      type = types.str;
      description = "Desktop and lock screen wallpaper (a path or URL Plasma can read).";
    };

    launcherKeys = mkOption {
      type = types.listOf types.str;
      example = [ "Meta" "Meta+Space" ];
      description = ''
        Global shortcuts that toggle vicinae. A bare "Meta" takes the Meta
        tap from Plasma (only for hosts where nothing else needs it).
      '';
    };

    glass.batteryProfiles = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Lighter Glass effect settings on battery: PowerDevil switches them
        when it loads each power profile. For laptops.
      '';
    };

    systemMenu.extraEntries = mkOption {
      type = types.listOf (
        types.nullOr (
          types.submodule {
            options = {
              text = mkOption { type = types.str; };
              icon = mkOption { type = types.str; };
              cmd = mkOption { type = types.str; };
            };
          }
        )
      );
      default = [ ];
      description = "Host entries after \"Shut Down…\" in the system menu; null is a separator.";
    };

    tailnetMenu = {
      remotes = mkOption {
        type = types.listOf types.attrs;
        description = ''
          Remote desktops in the tailnet menu, each
          `{ name; host; profile; port; desktop; icon; tailnet; }`: `profile`
          is the Remmina profile file, `desktop` the virtual desktop it opens
          on (matching the host's window rules; 0 stays put), and
          `tailnet = false` for hosts reached through a subnet route, which
          have no tailscale status of their own.
        '';
      };

      controls = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Tailscale on/off and exit-node controls in the tailnet menu. Off for
          hosts whose tailscale shouldn't be toggled from the desktop.
        '';
      };
    };
  };
}
