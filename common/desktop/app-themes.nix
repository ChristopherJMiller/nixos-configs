# Catppuccin Macchiato in the host's accent (fleet.theme.accent) for the apps
# that don't follow the Plasma colour scheme. Each route leaves the app's
# profile and sign-in untouched:
#
# - Firefox: theme add-on force-installed by policy. No `profiles` are set,
#   so home-manager never writes profiles.ini. Switch to it once in
#   about:addons → Themes.
# - Spotify: Spicetify-patched client with the Catppuccin theme; login lives
#   in ~/.config/spotify, which it doesn't touch. Pick the accent once in the
#   theme's settings inside Spotify.
# - Element: theme defined in config.json; the session is in IndexedDB.
#   Select it once in Settings → Appearance if another theme is chosen.
# - Discord: see ./discord.nix (Vencord theme, enabled automatically).
# - Telegram: palette dropped in ~/.local/share/themes/telegram; apply it
#   once via Settings → Chat Settings → Choose from file (Telegram keeps
#   themes inside its own data, so this can't be declarative).
#
# Each accent needs its assets pinned here and vendored in ./themes; an
# accent without them fails evaluation, naming what's missing.
pkgs-unstable:

{
  lib,
  pkgs,
  osConfig,
  spicePkgs,
  ...
}:

let
  inherit (osConfig.fleet.theme) accent;
  missing = asset: throw "common/desktop/app-themes.nix: no pinned ${asset} for accent '${accent}'";
  vendored = asset: path: if builtins.pathExists path then path else missing asset;

  # Mozilla-signed releases from github.com/catppuccin/firefox. Each accent
  # is its own add-on with its own ID (from the xpi's manifest.json).
  firefoxThemes = {
    mauve = {
      id = "{998d0435-a079-4dcc-ad24-7333b3463bca}";
      hash = "sha256-9a9i7Wvwwn1BL2gyVTXjn95O0IxFtf2dkob6++27nkc=";
    };
    teal = {
      id = "{658bd4ed-c245-454a-8fd6-fd9de5e1b046}";
      hash = "sha256-5s6pIZHWqUximyZUte/EKvJA2b+FeCmCe8vq5lqEC6s=";
    };
  };
  firefoxPin = firefoxThemes.${accent} or (missing "Firefox theme");
  firefoxTheme = pkgs.fetchurl {
    url = "https://github.com/catppuccin/firefox/releases/download/old/catppuccin_macchiato_${accent}.xpi";
    inherit (firefoxPin) hash;
  };

  # From element.catppuccin.com/macchiato/<accent>.json, verbatim.
  # More contrast than upstream: Element's panes share one canvas token, so
  # darken it to crust with raised surfaces (menus, dialogs) on mantle and
  # hover/selection on base, lift the panel dividers from surface0 to
  # surface2, and brighten secondary text to subtext1. None of these are
  # accent colours.
  elementTheme =
    lib.recursiveUpdate
      (lib.importJSON (vendored "Element theme" ./themes/element-catppuccin-macchiato-${accent}.json))
      {
        compound = {
          "--cpd-color-theme-bg" = "#181926";
          "--cpd-color-bg-canvas-default" = "#181926";
          "--cpd-color-bg-canvas-default-level-1" = "#1e2030";
          "--cpd-color-bg-subtle-secondary" = "#24273a";
          "--cpd-color-bg-subtle-primary" = "#5b6078";
          "--cpd-color-text-secondary" = "#b8c0e0";
        };
      };

  # From github.com/catppuccin/telegram with the accent switched (see the
  # file's header).
  telegramPalette = "catppuccin-macchiato-${accent}.tdesktop-palette";
in
{
  programs.firefox = {
    enable = true;
    # Keep the existing profile where it is (silences the 26.05 default-path
    # change warning; the new XDG default would mean moving ~/.mozilla).
    configPath = ".mozilla/firefox";
    policies.ExtensionSettings.${firefoxPin.id} = {
      installation_mode = "force_installed";
      install_url = "file://${firefoxTheme}";
    };
  };

  programs.spicetify = {
    enable = true;
    theme = spicePkgs.themes.catppuccin;
    colorScheme = "macchiato";
  };

  programs.element-desktop = {
    enable = true;
    # Unstable: stable's electron isn't in the binary cache. Its launcher
    # LD_PRELOADs unstable's sqlcipher (for search), and everything Element
    # starts inherits that, including xdg-open → kde-open. The system's
    # kde-open is on stable's older glibc, so it died loading that sqlcipher
    # ("GLIBC_2.44 not found"), the browser never opened, and sign-in (which
    # goes through the browser now) stalled while the web app worked.
    # Electron opens links with the first xdg-open on PATH: this one drops
    # the preload and hands over to the system's.
    package =
      let
        xdgOpen = pkgs.writeShellScriptBin "xdg-open" ''
          unset LD_PRELOAD
          exec ${pkgs.xdg-utils}/bin/xdg-open "$@"
        '';
      in
      pkgs.symlinkJoin {
        name = "element-desktop-${pkgs-unstable.element-desktop.version}";
        paths = [ pkgs-unstable.element-desktop ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/element-desktop --prefix PATH : ${xdgOpen}/bin
        '';
        inherit (pkgs-unstable.element-desktop) meta;
      };
    settings = {
      setting_defaults = {
        custom_themes = [ elementTheme ];
        # Element's bundled Inter reads thin on the dark theme; use the
        # desktop's Atkinson Hyperlegible Next (./ui.nix).
        useSystemFont = true;
        systemFont = "Atkinson Hyperlegible Next";
      };
      default_theme = "custom-${elementTheme.name}";
    };
  };

  xdg.dataFile."themes/telegram/${telegramPalette}".source =
    vendored "Telegram palette" ./themes/telegram-${telegramPalette};
}
