# The glass desktop's look: Catppuccin Macchiato in the host's accent with
# frosted translucency throughout (Glass/Better Blur DX effects, the Glass Qt
# style, Darkly decorations), Atkinson Hyperlegible Next, vicinae on
# fleet.desktop.launcherKeys. The effects and decoration packages are
# installed system-wide by ./nixos.nix.
{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:

let
  cfg = config.fleet.desktop;
  uiFont = (import ./ui.nix).font;

  inherit (osConfig.fleet.theme) accent;
  Accent = lib.toSentenceCase accent;
  accentHex = lib.toUpper (import ../theme/palette.nix).${accent};

  # Plasma style: a full copy of Breeze (which follows the colour scheme)
  # with popup and tooltip backgrounds at 50% instead of 85% opacity, so
  # notifications, tray popups, the calendar and the top-bar menus show the
  # blur behind them. (Named after celebi, where it started.)
  glassStyle = pkgs.runCommand "plasma-style-celebi-glass" { nativeBuildInputs = [ pkgs.jq ]; } ''
    cp -r --no-preserve=mode ${pkgs.kdePackages.libplasma}/share/plasma/desktoptheme/default $out
    for svg in translucent/dialogs/background translucent/widgets/tooltip; do
      gunzip -c "$out/$svg.svgz" | sed 's/opacity:0\.85;/opacity:0.5;/g' | gzip -n > "$out/$svg.svgz.new"
      mv "$out/$svg.svgz.new" "$out/$svg.svgz"
      gunzip -c "$out/$svg.svgz" | grep -q 'opacity:0\.5;'
    done
    jq '.KPlugin.Id = "celebi-glass" | .KPlugin.Name = "Breeze Glass (celebi)"' \
      "$out/metadata.json" > metadata.json
    mv metadata.json "$out/metadata.json"
  '';

  catppuccinKde = pkgs.catppuccin-kde.override {
    flavour = [ "macchiato" ];
    accents = [ accent ];
  };

  # The Catppuccin scheme with nearly clear title bar colours: Darkly lets
  # KWin blur the title bar, and Glass tints it like the window bodies, so
  # windows read as one sheet of glass. Everything else is unchanged.
  colorScheme = "CatppuccinMacchiato${Accent}Glass";
  glassColors = pkgs.runCommand "${colorScheme}.colors" { } ''
    sed -e 's/^activeBackground=36, 39, 58$/activeBackground=36, 39, 58, 40/' \
        -e 's/^inactiveBackground=24, 25, 38$/inactiveBackground=24, 25, 38, 40/' \
        -e 's/^Name=Catppuccin Macchiato ${Accent}$/Name=Catppuccin Macchiato ${Accent} (glass title bars)/' \
        ${catppuccinKde}/share/color-schemes/CatppuccinMacchiato${Accent}.colors > $out
    grep -q '^activeBackground=36, 39, 58, 40$' $out
    grep -q '^inactiveBackground=24, 25, 38, 40$' $out
  '';

  # Which blur replacement KWin runs (both are installed by ./nixos.nix):
  # "glass" for the liquid-glass look, or "better_blur_dx" for plain frosted
  # glass.
  blurEffect = "glass";

  # The Glass settings that cost the most GPU time, plugged in vs on battery:
  # popups and notifications blur a notch stronger than the bars, plus edge
  # lighting and refraction; on battery a lighter blur and neither extra.
  # glass-power applies one set when PowerDevil switches profile.
  glassPowered = {
    ac = {
      BlurStrength = 10;
      DockBlurStrength = 8;
      EdgeLighting = true;
      RefractionStrength = 8;
    };
    battery = {
      BlurStrength = 6;
      DockBlurStrength = 6;
      EdgeLighting = false;
      RefractionStrength = 0;
    };
  };

  glassPower = pkgs.writeShellApplication {
    name = "glass-power";
    runtimeInputs = [
      pkgs.kdePackages.kconfig
      pkgs.kdePackages.qttools
    ];
    text =
      let
        apply = settings: lib.concatStrings (lib.mapAttrsToList (key: value: ''
          kwriteconfig6 --file kwinrc --group Effect-blurplus --key ${key} ${if builtins.isBool value then lib.boolToString value else toString value}
        '') settings);
      in
      ''
        case "''${1:-}" in
          ac)
        ${apply glassPowered.ac}    ;;
          battery)
        ${apply glassPowered.battery}    ;;
          *) echo "usage: glass-power ac|battery" >&2; exit 2 ;;
        esac
        qdbus org.kde.KWin /Effects org.kde.kwin.Effects.reconfigureEffect glass >/dev/null || true
      '';
  };
in
{
  xdg.dataFile."plasma/desktoptheme/celebi-glass".source = glassStyle;

  xdg.dataFile."color-schemes/${colorScheme}.colors".source = glassColors;

  home.packages = [
    catppuccinKde
    # Papirus-Dark with Catppuccin-tinted folders (workspace.iconTheme below).
    (pkgs.catppuccin-papirus-folders.override {
      flavor = "macchiato";
      inherit accent;
    })
  ];

  # App launcher on fleet.desktop.launcherKeys. With no query it shows
  # favorites first, then apps ranked by how often and how recently they're
  # opened, so the key, ↓, Enter reaches the usual suspects. Translucent with
  # KWin blur behind it.
  programs.vicinae = {
    enable = true;
    systemd.enable = true;
    themes."catppuccin-macchiato-${accent}" = {
      meta = {
        version = 1;
        name = "Catppuccin Macchiato ${Accent}";
        description = "Catppuccin Macchiato with the ${accent} accent";
        variant = "dark";
        inherits = "catppuccin-macchiato";
      };
      colors.core = {
        accent = accentHex;
        accent_foreground = "#24273A";
      };
    };
    settings = {
      pop_to_root_on_close = true;
      favorites = [
        "applications:firefox"
        "applications:kitty"
        "applications:obsidian"
        "applications:org.remmina.Remmina"
        "applications:com.anthropic.Claude"
        "applications:chatgpt"
      ];
      theme.dark.name = "catppuccin-macchiato-${accent}";
      font.normal.family = uiFont;
      launcher_window = {
        opacity = 0.82;
        material = "auto";
        rounding = 16;
      };
    };
  };

  programs.plasma = {
    # One wallpaper on every screen, unless the host has a portrait one: then
    # the script below picks per screen.
    workspace.wallpaper = lib.mkIf (cfg.portraitWallpaper == null) cfg.wallpaper;

    # Each desktop gets the image for its screen's shape. By shape rather
    # than plasma-manager's per-screen-number list, since screen numbers move
    # when monitors are replugged or reprioritised; and at every login, so a
    # new or rotated screen is picked up too.
    startup.desktopScript.fleet_wallpapers = lib.mkIf (cfg.portraitWallpaper != null) {
      priority = 1;
      runAlways = true;
      text = ''
        const landscape = "file://${cfg.wallpaper}";
        const portrait = "file://${cfg.portraitWallpaper}";
        for (const desktop of desktops()) {
          const screen = screenGeometry(desktop.screen);
          desktop.wallpaperPlugin = "org.kde.image";
          desktop.currentConfigGroup = ["Wallpaper", "org.kde.image", "General"];
          desktop.writeConfig("Image", screen.height > screen.width ? portrait : landscape);
        }
      '';
    };

    # Color scheme only (not the full look-and-feel package, which would reset
    # the host's panel layout). The Breeze Plasma style and window decorations
    # pick up the colors from it.
    workspace.colorScheme = colorScheme;
    workspace.iconTheme = "Papirus-Dark";
    workspace.theme = "celebi-glass";

    # Glass Qt style (the Glass effect's companion): see-through window
    # bodies, menus, toolbars, tab bars and Dolphin's sidebar, blurred and
    # tinted by KWin. Darkly for the window decoration: Breeze-style symbol
    # buttons (Glass's own decoration has fixed macOS-style circles), and it
    # requests blur for its title bar, which glassColors makes see-through.
    workspace.widgetStyle = "Glass";
    workspace.windowDecorations = {
      library = "org.kde.darkly";
      theme = "Darkly";
    };
    configFile.darklyrc = {
      # In units of the decoration's small spacing (~2px, max 8): 5 is ~10px,
      # matching the Glass blur's window corner radius.
      Common = {
        CornerRadius = 5;
        # Attached to the window (Darkly floats it with a gap by default).
        FloatingTitlebar = false;
      };
      Windeco = {
        TitleAlignment = "AlignCenterFullWidth";
        DrawTitleBarSeparator = false;
      };
    };
    configFile.glassrc.Style = {
      MenuOpacity = 75;
      MenuBarOpacity = 70;
      ToolBarOpacity = 70;
      TabBarOpacity = 80;
      DolphinSidebarOpacity = 60;
    };

    # Lighter glass on battery (see glassPowered); PowerDevil runs this when
    # it loads each power profile.
    configFile.powerdevilrc = lib.mkIf cfg.glass.batteryProfiles {
      "AC/RunScript".ProfileLoadCommand = "${lib.getExe glassPower} ac";
      "Battery/RunScript".ProfileLoadCommand = "${lib.getExe glassPower} battery";
      "LowBattery/RunScript".ProfileLoadCommand = "${lib.getExe glassPower} battery";
    };

    # Installed system-wide by ./nixos.nix so SDDM shares it.
    workspace.cursor = {
      theme = "Bibata-Modern-Classic";
      size = osConfig.fleet.desktop.cursorSize;
    };

    # Lock screen on the desktop wallpaper; its colours and font already
    # follow the scheme and fonts below, so it matches the login screen.
    kscreenlocker.appearance.wallpaper = cfg.wallpaper;

    kwin = {
      # No window-menu icon on the left; keep the pin (all desktops) on the
      # right next to the usual buttons.
      titlebarButtons = {
        left = [ ];
        right = [
          "help"
          "on-all-desktops"
          "minimize"
          "maximize"
          "close"
        ];
      };

      # Stock blur off: Better Blur DX (below) replaces it.
      effects.blur.enable = false;

      # macOS-style genie into the dock icon.
      effects.minimization.animation = "magiclamp";
    };

    # Atkinson Hyperlegible Next for the UI, chosen for legibility; emoji
    # come from the fontconfig fallback set up in ./nixos.nix. Window
    # titles a touch heavier, Mac-style.
    fonts =
      let
        ui = pointSize: weight: {
          family = uiFont;
          inherit pointSize weight;
        };
      in
      {
        general = ui 10 400;
        menu = ui 10 400;
        toolbar = ui 10 400;
        windowTitle = ui 10 600;
        small = ui 8 400;
      };

    configFile.kwinrc = {
      Plugins = {
        better_blur_dxEnabled = blurEffect == "better_blur_dx";
        glassEnabled = blurEffect == "glass";
        # Darkly rounds window corners itself; the separate rounded-corners
        # effect clipped them again at a different radius.
        kwin4_effect_shapecornersEnabled = false;
      };

      # Frosted glass behind translucent panels, popups and vicinae: strong
      # blur, a little noise against banding, extra saturation so the
      # wallpaper's color shows through, and a mild refraction bulge at the
      # edges for the liquid-glass highlight.
      Effect-better-blur-dx = {
        BlurStrength = 8;
        NoiseStrength = 3;
        Brightness = 95;
        Saturation = 175;
        Contrast = 100;
        CornerRadius = 10;
        WindowClasses = "";
        RefractionStrength = 6;
        RefractionMode = 0;
        RefractionEdgeSize = 14;
        RefractionCornerRadius = 10;
      };

      # Glass: the same frosted base plus edge lighting (a brighter rim) and
      # a stronger refraction bulge with a hint of RGB fringing, for the
      # liquid-glass look on windows and popups. Panels are left to Panel
      # Colorizer's own shape (no Glass corner radius, rim or refraction):
      # those also hit the full-width top bar, rounding its ends and lining
      # its screen edges.
      Effect-blurplus = glassPowered.ac // {
        NoiseStrength = 3;
        Brightness = 0.95;
        Saturation = 1.6;
        Contrast = 1.0;
        RefractionEdgeSize = 14;
        RefractionNormalPow = 2;
        RefractionRGBFringing = 2;
        TopCornerRadius = 10;
        BottomCornerRadius = 10;
        MenuCornerRadius = 8;
        DockCornerRadius = 0;
        # Despite the name, true *excludes* panels from edge lighting.
        EdgeLightingDock = true;
        RefractionExcludeDocks = true;
        # The Glass app style draws window backgrounds fully transparent and
        # relies on this tint for the frosted body: Catppuccin base at ~78%.
        # Panels, menus, popups/notifications and tooltips already paint
        # their own backgrounds, so they're left untinted.
        TintColor = "#C824273A";
        ExcludeDocks = true;
        ExcludeMenus = true;
        ExcludeOSD = true;
        ExcludeTooltips = true;
        WindowClasses = "";
      };
    };

    # Keep notifications coming during fullscreen apps (Plasma holds them
    # by default), so local pings still show over a fullscreen Remmina
    # session.
    configFile.plasmanotifyrc.DoNotDisturb.WhenFullscreen = false;

    # KRunner stays on Alt+Space for searching everything else (files,
    # calculator, ...), dropping down from the top.
    krunner = {
      position = "top";
      historyBehavior = "enableSuggestions";
    };

    # In Plasma 6 a bare Meta tap is an ordinary global shortcut, so take it
    # from plasmashell (whose launcher applet is gone) and give the launcher
    # keys to vicinae. Written to both places kglobalaccel keeps desktop-file
    # shortcuts, since it had already copied the old binding into the
    # services group.
    hotkeys.commands.launcher = {
      name = "App launcher";
      keys = cfg.launcherKeys;
      command = "${pkgs.vicinae}/bin/vicinae toggle";
    };
    shortcuts."services/plasma-manager-commands.desktop".launcher = cfg.launcherKeys;
    shortcuts.plasmashell."activate application launcher" = [ ];
    # Cleared so a Meta tap can't double-fire alongside (or, on hosts
    # without it in launcherKeys, instead of) the shortcut above.
    configFile.kwinrc.ModifierOnlyShortcuts.Meta = "";
  };
}
