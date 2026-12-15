# The glass Plasma desktop, home-manager half (celebi, rowlett): Catppuccin
# Macchiato in the host's accent (fleet.theme.accent) with frosted
# translucency, vicinae as the launcher, and the system and tailnet menus for
# the top bar. Each host lays out its own panels with ./panels.nix. The system
# half (login, effects, fonts) is ./nixos.nix.
{ config, lib, ... }:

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
    wallpaperDir = mkOption {
      type = types.str;
      default = "${config.home.homeDirectory}/Pictures/Wallpapers/current";
      defaultText = lib.literalExpression ''"''${config.home.homeDirectory}/Pictures/Wallpapers/current"'';
      description = ''
        Where a host's wallpapers live: a folder in the home directory, never
        the repo or the store (the repo is public, and most wallpaper art
        can't be redistributed). It holds `landscape.png` and `portrait.png`,
        usually symlinks into a project folder beside it
        (~/Pictures/Wallpapers/<project>/), so changing wallpaper is
        repointing a link and logging in again (or running
        ~/.local/share/plasma-manager/run_all.sh), with no rebuild.
      '';
    };

    wallpaper = mkOption {
      type = types.str;
      default = "${config.fleet.desktop.wallpaperDir}/landscape.png";
      defaultText = lib.literalExpression ''"''${config.fleet.desktop.wallpaperDir}/landscape.png"'';
      description = ''
        Desktop wallpaper for landscape screens, and the lock screen's on
        every screen (a path or URL Plasma can read). A host can point it at
        an image in its own directory instead when that image may be
        redistributed (celebi).
      '';
    };

    portraitWallpaper = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = lib.literalExpression ''"''${config.fleet.desktop.wallpaperDir}/portrait.png"'';
      description = ''
        Desktop wallpaper for screens taller than they are wide (rotated
        monitors), picked per screen at every login (./theme.nix). null:
        every screen gets `wallpaper`.
      '';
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
