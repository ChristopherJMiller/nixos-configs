# One lightweight XFCE setup for devbox's desktop and rowlett's xrdp session:
# Catppuccin Macchiato in the host's accent (fleet.theme.accent), no
# compositing (RDP renders directly), and two panels:
#
#   top:    ❄ <host name> (whisker menu) ……………………………… tray  clock
#   bottom: launchers | window buttons
#
# The host name on the menu button and a thin line under the top panel are
# in the accent, so it's clear at a glance which machine a session is on.
#
# Panel config is xfconf-backed XML shipped read-only from the store with
# `force = true` (overwriting whatever XFCE's first-run panel dialog wrote);
# right-click tweaks won't persist, edit this file instead. To apply after a
# rebuild without logging out: `systemctl --user restart xfconfd` (it caches
# channels and doesn't watch the files), then `xfce4-panel -r` in the session.
{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:

let
  inherit (lib) mkOption types;
  cfg = config.fleet.xfce;
  inherit (osConfig.fleet.theme) accent;
  themeName = cfg.themePackage.themeName;
  iconPackage = pkgs.catppuccin-papirus-folders.override {
    flavor = "macchiato";
    inherit accent;
  };

  # Launcher plugins are 10, 11, …; then the separator and window buttons.
  launcherId = i: 10 + i;
  separatorId = launcherId (builtins.length cfg.launchers);
  tasklistId = separatorId + 1;
  launcherFile = l: "${builtins.head (lib.splitString " " l.exec)}.desktop";

  bool = b: if b then "true" else "false";
  intValues = ids: lib.concatMapStrings (id: ''
    <value type="int" value="${toString id}"/>
  '') ids;
  # Re-indents a spliced block to its place in the XML (cosmetic).
  indent = n: s: lib.concatMapStringsSep "\n" (l: if l == "" then l else lib.strings.replicate n " " + l) (lib.splitString "\n" (lib.removeSuffix "\n" s));

  panelXml = ''
    <?xml version="1.0" encoding="UTF-8"?>
    <channel name="xfce4-panel" version="1.0">
      <property name="configver" type="int" value="2"/>
      <property name="panels" type="array">
        <value type="int" value="1"/>
        <value type="int" value="2"/>
        <property name="dark-mode" type="bool" value="true"/>
        <property name="panel-1" type="empty">
          <property name="position" type="string" value="p=6;x=0;y=0"/>
          <property name="length" type="uint" value="100"/>
          <property name="position-locked" type="bool" value="true"/>
          <property name="icon-size" type="uint" value="16"/>
          <property name="size" type="uint" value="30"/>
          <property name="plugin-ids" type="array">
    ${indent 8 (intValues [ 1 2 3 4 ])}
          </property>
        </property>
        <property name="panel-2" type="empty">
          <property name="position" type="string" value="p=8;x=0;y=0"/>
          <property name="length" type="uint" value="100"/>
          <property name="position-locked" type="bool" value="true"/>
          <property name="icon-size" type="uint" value="22"/>
          <property name="size" type="uint" value="36"/>
          <property name="plugin-ids" type="array">
    ${indent 8 (intValues (lib.genList launcherId (builtins.length cfg.launchers) ++ [ separatorId tasklistId ]))}
          </property>
        </property>
      </property>
      <property name="plugins" type="empty">
        <property name="plugin-1" type="string" value="whiskermenu">
          <property name="button-icon" type="string" value="nix-snowflake-white"/>
          <property name="show-button-title" type="bool" value="${bool true}"/>
          <property name="button-title" type="string" value="${lib.escapeXML cfg.label}"/>
        </property>
        <property name="plugin-2" type="string" value="separator">
          <property name="expand" type="bool" value="true"/>
          <property name="style" type="uint" value="0"/>
        </property>
        <property name="plugin-3" type="string" value="systray">
          <property name="square-icons" type="bool" value="true"/>
        </property>
        <property name="plugin-4" type="string" value="clock">
          <property name="digital-layout" type="uint" value="3"/>
          <property name="digital-time-format" type="string" value="%a %b %-d  %H:%M"/>
        </property>
    ${indent 4 (lib.concatImapStrings (i: l: ''
      <property name="plugin-${toString (launcherId (i - 1))}" type="string" value="launcher">
        <property name="items" type="array">
          <value type="string" value="${launcherFile l}"/>
        </property>
      </property>
    '') cfg.launchers)}
        <property name="plugin-${toString separatorId}" type="string" value="separator">
          <property name="style" type="uint" value="1"/>
        </property>
        <property name="plugin-${toString tasklistId}" type="string" value="tasklist">
          <property name="grouping" type="uint" value="1"/>
          <property name="show-labels" type="bool" value="true"/>
        </property>
      </property>
    </channel>
  '';

  # Each launcher plugin reads its .desktop file from launcher-<id>/.
  launcherDesktop = l: {
    force = true;
    text = ''
      [Desktop Entry]
      Version=1.0
      Type=Application
      Name=${l.name}
      Exec=${l.exec}
      Icon=${l.icon}
      Terminal=false
      StartupNotify=true
    '';
  };
in
{
  options.fleet.xfce = {
    launchers = mkOption {
      type = types.listOf (
        types.submodule {
          options = {
            name = mkOption { type = types.str; };
            exec = mkOption { type = types.str; };
            icon = mkOption { type = types.str; };
          };
        }
      );
      default = [ ];
      description = "Bottom panel launchers, in order.";
    };

    label = mkOption {
      type = types.str;
      default = osConfig.networking.hostName;
      defaultText = lib.literalExpression "osConfig.networking.hostName";
      description = "Name on the whisker menu button, shown in the accent.";
    };

    manageGtk = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Also set the GTK theme, icons, font and cursor through home-manager
        (gtk.*, home.pointerCursor). Only where XFCE is the sole desktop: on
        rowlett, Plasma owns the GTK settings files, so XFCE is themed
        through xsettings alone.
      '';
    };

    themePackage = mkOption {
      type = types.package;
      readOnly = true;
      default = import ./theme.nix {
        inherit pkgs accent;
        accentHex = (import ../theme/palette.nix).${accent};
      };
      defaultText = lib.literalMD "Catppuccin Macchiato GTK/xfwm4 theme in the host's accent";
      description = "The session's GTK + xfwm4 theme (`themeName` in passthru).";
    };
  };

  config = lib.mkMerge [
    {
      # Theme and icons where xsettings can find them, either way.
      home.packages = [
        cfg.themePackage
        iconPackage
      ];

      # xfsettingsd owns the GTK theme in XFCE; GTK settings.ini alone loses
      # to it.
      xfconf.settings = {
        xsettings = {
          "Net/ThemeName" = themeName;
          "Net/IconThemeName" = "Papirus-Dark";
          "Gtk/FontName" = "Atkinson Hyperlegible Next 11";
          "Gtk/MonospaceFontName" = "JetBrainsMono Nerd Font 11";
          "Gtk/CursorThemeName" = "Bibata-Modern-Classic";
          "Gtk/CursorThemeSize" = 24;
        };
        xfwm4 = {
          "general/theme" = themeName;
          "general/title_font" = "Atkinson Hyperlegible Next Bold 11";
          # Window menu left; minimise, maximise, close right (xfwm4's default).
          "general/button_layout" = "O|HMC";
          # RDP renders directly; compositing adds work and can leave stale
          # frames.
          "general/use_compositing" = false;
        };
      };

      xdg.configFile = {
        "xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml" = {
          force = true;
          text = panelXml;
        };
      }
      // lib.listToAttrs (
        lib.imap0 (i: l: {
          name = "xfce4/panel/launcher-${toString (launcherId i)}/${launcherFile l}";
          value = launcherDesktop l;
        }) cfg.launchers
      );
    }

    (lib.mkIf cfg.manageGtk {
      gtk = {
        enable = true;
        font = {
          name = "Atkinson Hyperlegible Next";
          package = pkgs.atkinson-hyperlegible-next;
          size = 11;
        };
        theme = {
          name = themeName;
          package = cfg.themePackage;
        };
        iconTheme = {
          name = "Papirus-Dark";
          package = iconPackage;
        };
        gtk3.extraConfig.gtk-application-prefer-dark-theme = true;
        gtk4 = {
          theme = config.gtk.theme;
          extraConfig.gtk-application-prefer-dark-theme = true;
        };
      };

      home.pointerCursor = {
        name = "Bibata-Modern-Classic";
        package = pkgs.bibata-cursors;
        size = 24;
        gtk.enable = true;
        x11.enable = true;
      };
    })
  ];
}
