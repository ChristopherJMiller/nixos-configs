# PS3 games as desktop apps. One shared RPCS3 setup (~/.config/rpcs3, with its
# firmware, RPCN account and controller config; RPCS3's own window is the
# general library), plus a launcher per game that provisions the game's disc
# key, updates and patches from the Nix store, then boots straight into it.
#
# Games are modules of their own (e.g. ./lbp2.nix), imported next to this one.
#
# State lives in ~/.config/rpcs3 as RPCS3 expects: the launchers copy store
# trees into dev_hdd0 (RPCS3 and the games write next to those files), and
# record what they copied in ~/.config/rpcs3/nix-ps3 so later launches skip it.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.programs.ps3;
  ps3 = import ./lib.nix { inherit lib pkgs; };

  gameModule = _: {
    options = {
      title = mkOption {
        type = types.str;
        description = "Name of the launcher.";
      };
      titleId = mkOption {
        type = types.str;
        example = "BCUS98245";
        description = "Title ID the game's updates install under (dev_hdd0/game/<titleId>).";
      };
      disc = {
        iso = mkOption {
          type = types.package;
          description = "The disc image (an encrypted Redump ISO; see lib.nix's redumpPs3Disc).";
        };
        key = mkOption {
          type = types.package;
          description = "The disc's 16-byte binary key (Redump's .key file).";
        };
      };
      updates = mkOption {
        type = types.listOf types.package;
        default = [ ];
        description = "Update PKGs, in install order.";
      };
      patch = mkOption {
        type = types.nullOr (types.functionTo types.package);
        default = null;
        description = ''
          Given the installed updates (a dev_hdd0 tree), builds files to lay
          over dev_hdd0 after them, e.g. a patched EBOOT.BIN.
        '';
      };
      runtimeFiles = mkOption {
        type = types.attrsOf types.str;
        default = { };
        example."plugins/patchwork/patchwork_lobby_password.txt" = "/home/me/.config/lbp-join-key";
        description = ''
          Files copied into dev_hdd0 (attribute name, relative to it) from
          these absolute paths at each launch, for things that should stay
          out of the store. Removed from dev_hdd0 while the source is missing.
        '';
      };
      settings = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = ''
          RPCS3 config.yml to boot this game with (--config) instead of the
          global one. Being in the store, changes made from RPCS3's GUI
          don't stick for launches through this launcher.
        '';
      };
    };
  };

  mkGame =
    name: game:
    let
      installed = ps3.installPs3Updates name game.updates;
      overlay = if game.patch == null then "" else game.patch installed;
      icon = ps3.squareIcon name "${installed}/game/${game.titleId}/ICON0.PNG";
      # RPCS3 looks for <ISO name>.key in its redump key folder.
      keyName = lib.removeSuffix ".iso" (baseNameOf game.disc.iso) + ".key";
    in
    rec {
      launcher = pkgs.writeShellApplication {
        name = "ps3-${name}";
        runtimeInputs = [
          cfg.package
          pkgs.coreutils
          pkgs.libnotify
        ];
        text = ''
          rpcs3_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/rpcs3"
          hdd0="$rpcs3_dir/dev_hdd0"
          stamps="$rpcs3_dir/nix-ps3"
          mkdir -p "$stamps"

          notify() {
            notify-send --app-name=RPCS3 --icon=${icon} ${lib.escapeShellArg game.title} "$1" || true
          }

          copy_tree() {
            cp -rT --no-preserve=mode,ownership --reflink=auto "$1" "$hdd0"
          }

          # Firmware. A headless RPCS3 aborts during teardown after installing,
          # so check the installed version file instead of its exit status.
          if [ "$(cat "$stamps/firmware" 2>/dev/null)" != ${cfg.firmware} ]; then
            notify "Installing PS3 system software…"
            rm -f "$rpcs3_dir/dev_flash/vsh/etc/version.txt"
            rpcs3 --headless --installfw ${cfg.firmware} || true
            if [ ! -s "$rpcs3_dir/dev_flash/vsh/etc/version.txt" ]; then
              notify "Installing PS3 system software failed; see ''${XDG_CACHE_HOME:-$HOME/.cache}/rpcs3/RPCS3.log"
              exit 1
            fi
            echo ${cfg.firmware} > "$stamps/firmware"
          fi

          # Updates, then the patch over them. Recopy the updates when they
          # changed, or when a patch went away (to restore what it replaced).
          stamp="$stamps/${game.titleId}"
          had_installed="" had_overlay=""
          if [ -f "$stamp" ]; then
            read -r had_installed had_overlay < "$stamp" || true
          fi
          if [ "$had_installed" != ${installed} ] || [ "$had_overlay" != "${overlay}" ]; then
            if [ "$had_installed" != ${installed} ]${
              lib.optionalString (overlay == "") ''|| [ -n "$had_overlay" ]''
            }; then
              notify "Installing game updates…"
              copy_tree ${installed}
            fi
            ${lib.optionalString (overlay != "") "copy_tree ${overlay}"}
            echo ${installed} "${overlay}" > "$stamp"
          fi

          ${lib.concatStrings (
            lib.mapAttrsToList (dest: src: ''
              if [ -e ${lib.escapeShellArg src} ]; then
                install -Dm600 ${lib.escapeShellArg src} "$hdd0"/${lib.escapeShellArg dest}
              else
                rm -f "$hdd0"/${lib.escapeShellArg dest}
              fi
            '') game.runtimeFiles
          )}
          install -Dm644 ${game.disc.key} "$rpcs3_dir/data/redump/${keyName}"

          # Windowed; Alt+Enter toggles fullscreen.
          exec rpcs3 --no-gui ${
            lib.optionalString (game.settings != null) "--config ${game.settings}"
          } ${game.disc.iso}
        '';
      };

      desktopEntry = {
        name = game.title;
        genericName = "PlayStation 3 game";
        exec = "${launcher}/bin/ps3-${name}";
        icon = "${icon}";
        categories = [ "Game" ];
      };
    };

  games = lib.mapAttrs mkGame cfg.games;
in
{
  options.programs.ps3 = {
    enable = lib.mkEnableOption "RPCS3 with declaratively provisioned PS3 games";

    package = mkOption {
      type = types.package;
      default = pkgs.callPackage ../../packages/rpcs3-appimage { };
      description = "RPCS3 to use.";
    };

    firmware = mkOption {
      type = types.package;
      # Sony's current system software (4.93); RPCS3 needs it installed once.
      # Newer releases are listed at
      # http://fus01.ps3.update.playstation.net/update/ps3/list/us/ps3-updatelist.txt
      default = pkgs.fetchurl {
        url = "http://dus01.ps3.update.playstation.net/update/ps3/image/us/2026_0318_a2b60b6ac1d2e49e230144345616927c/PS3UPDAT.PUP";
        hash = "sha256-FYRx/YNPjqgDYTa2qrQ82Gx7pz15yjDgrzwP4AAc82U=";
      };
      description = "PS3 system software (PS3UPDAT.PUP) installed into RPCS3.";
    };

    games = mkOption {
      type = types.attrsOf (types.submodule gameModule);
      default = { };
      description = "Games to provision, each getting a launcher and desktop entry.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ] ++ lib.mapAttrsToList (_: g: g.launcher) games;
    xdg.desktopEntries = lib.mapAttrs (_: g: g.desktopEntry) games;
  };
}
