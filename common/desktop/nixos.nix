# The system half of the glass Plasma desktop (celebi, rowlett); the
# home-manager half is ./default.nix. Everything SDDM or KWin loads has to be
# installed system-wide, and the login theme follows fleet.theme.accent.
{
  config,
  lib,
  pkgs,
  customPackages,
  ...
}:

let
  cfg = config.fleet.desktop;
  inherit (config.fleet.theme) accent;
in
{
  options.fleet.desktop.cursorSize = lib.mkOption {
    type = lib.types.ints.positive;
    default = 20;
    description = "Bibata cursor size on the login screen and in Plasma (./theme.nix).";
  };

  options.fleet.desktop.loginBackground = lib.mkOption {
    type = lib.types.nullOr lib.types.path;
    default = null;
    description = ''
      Image for the SDDM login screen, copied into the store. null keeps the
      theme's plain Catppuccin background (SDDM can't read /home, and art
      that mustn't be redistributed can't go in the public repo).
    '';
  };

  config = {
    # Fixes logins that end in a black screen (why: ../../packages/sddm-patched).
    # mkForce because the plasma6 module sets the stock package outright.
    services.displayManager.sddm.package = lib.mkForce (
      import ../../packages/sddm-patched { inherit pkgs; }
    );

    # Catppuccin Macchiato login in the host's accent (package below), with
    # the Bibata cursor.
    services.displayManager.sddm.theme = "catppuccin-macchiato-${accent}";
    services.displayManager.sddm.settings.Theme = {
      CursorTheme = "Bibata-Modern-Classic";
      CursorSize = cfg.cursorSize;
    };

    environment.systemPackages = with pkgs; [
      # KWin effects for the glass look (enabled and tuned in ./theme.nix):
      # Better Blur DX or Glass (pick in ./theme.nix) replaces the stock blur.
      # Both are built against this system's KWin and only load into that
      # exact version, so a KWin bump needs a relogin after the switch.
      (customPackages pkgs).better-blur-dx
      (customPackages pkgs).kwin-glass
      # Glass Qt app style, selected in ./theme.nix.
      (customPackages pkgs).glass-style
      # Darkly, for its window decoration (Breeze-style buttons, blurred title bar).
      darkly

      # Draws the translucent panel backgrounds (configured per panel in
      # ./panels.nix); its blur-behind needs the bundled QML plugin, so it goes
      # here rather than in the user profile.
      plasma-panel-colorizer

      # Login screen and cursor; both need to be system-wide for SDDM to see
      # them. The cursor is also set for the Plasma session in ./theme.nix.
      (catppuccin-sddm.override (
        {
          flavor = "macchiato";
          inherit accent;
          font = "Atkinson Hyperlegible Next";
          fontSize = "11";
          userIcon = true;
        }
        // lib.optionalAttrs (cfg.loginBackground != null) {
          background = "${cfg.loginBackground}";
          loginBackground = true;
        }
      ))
      bibata-cursors
    ];

    # Atkinson Hyperlegible Next (Braille Institute, built so look-alike
    # letters stay distinct) as the UI and default sans font, ahead of the
    # shared Noto Sans → Noto Color Emoji fallback chain, which supplies emoji
    # and anything else it lacks. Must match ./ui.nix.
    fonts.packages = [ pkgs.atkinson-hyperlegible-next ];
    fonts.fontconfig.defaultFonts.sansSerif = lib.mkBefore [ "Atkinson Hyperlegible Next" ];
  };
}
