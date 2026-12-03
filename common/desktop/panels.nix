# Panel builders for the glass desktop: a Mac-style top bar and an
# auto-hiding floating dock, both drawn translucent by Panel Colorizer. Plain
# functions (not a module) so each host lays out its own panels:
#   let panels = import ../../common/desktop/panels.nix { inherit lib; };
#   in panels = [ (panels.topBar { … }) (panels.dock { … }) ];
{ lib }:

let
  uiFont = (import ./ui.nix).font;
in
rec {
  # Fixed-width spacer for the dock's ends (see the dock below).
  dockEdge = {
    panelSpacer = {
      expanding = false;
      length = 14;
    };
  };

  # A hidden Panel Colorizer instance per panel: it swaps the stock panel
  # background for a translucent Macchiato tint with blur behind and a faint
  # white hairline edge. Only the keys changed here; the widget merges them
  # over its own defaults.
  glass =
    { alpha
    , radius ? 0
    , borderSides ? null
    , shadow ? false
    }:
    let
      corners = {
        topLeft = radius;
        topRight = radius;
        bottomRight = radius;
        bottomLeft = radius;
      };
    in
    {
      name = "luisbocanegra.panel.colorizer";
      config.General = {
        hideWidget = true;
        # Its D-Bus preset-switching helper needs python3; not used here.
        enableDBusService = false;
        globalSettings = builtins.toJSON {
          nativePanel.background = {
            enabled = true;
            opacity = 0;
            inherit shadow;
          };
          panel.normal = {
            enabled = true;
            blurBehind = true;
            backgroundColor = {
              enabled = true;
              sourceType = 0;
              custom = "#24273A";
              inherit alpha;
            };
            radius = {
              enabled = radius > 0;
              corner = corners;
            };
            border = {
              enabled = true;
              width = 1;
              customSides = borderSides != null;
              custom.widths = if borderSides != null then borderSides else { };
              color = {
                enabled = true;
                sourceType = 0;
                custom = "#FFFFFF";
                alpha = 0.08;
              };
            };
          };
        };
      };
    };

  # Top bar, Mac-style: system menu (and the desktop pager, with `pager`) on
  # the left, the tailnet menu, tray then clock on the right. `trayHidden`
  # go to the tray's overflow; `trayExtra` are the tray's applets. `screen`
  # pins it to one output (null: Plasma's choice).
  topBar =
    { pager ? false
    , trayHidden
    , trayExtra
    , screen ? null
    }:
    {
      location = "top";
      height = 30;
      floating = false;
      opacity = "translucent";
      widgets =
        [
          (glass {
            alpha = 0.45;
            borderSides = {
              left = 0;
              right = 0;
              top = 0;
              bottom = 1;
            };
          })
          "xyz.chrismiller.systemmenu"
        ]
        ++ lib.optionals pager [
          {
            panelSpacer = {
              expanding = false;
              length = 6;
            };
          }
          {
            pager.general = {
              displayedText = "desktopNumber";
              showWindowOutlines = false;
              navigationWrapsAround = true;
            };
          }
        ]
        ++ [
          "org.kde.plasma.panelspacer"
          "xyz.chrismiller.tailnet"
          {
            systemTray.items.hidden = trayHidden;
            systemTray.items.extra = trayExtra;
          }
          {
            digitalClock = {
              # Without an explicit font the clock scales up to fill the
              # panel height.
              font = {
                family = uiFont;
                weight = 500;
                size = 9;
              };
              date.enable = true;
              date.format = {
                custom = "ddd d MMM";
              };
              date.position = "besideTime";
              time.showSeconds = "never";
            };
          }
        ];
    }
    // lib.optionalAttrs (screen != null) { inherit screen; };

  # Dock: only what's pinned (`launchers`, task manager URLs) or open, slides
  # up when the pointer hits the bottom edge.
  dock =
    { launchers
    , screen ? null
    }:
    {
      location = "bottom";
      height = 52;
      floating = true;
      lengthMode = "fit";
      alignment = "center";
      hiding = "autohide";
      opacity = "translucent";
      widgets = [
        (glass {
          alpha = 0.4;
          radius = 14;
          shadow = true;
        })
        # End margins as real spacers (not colorizer padding) so the
        # fit-to-content width grows with the running apps; at least the
        # radius, so the end tiles clear the rounded corners.
        dockEdge
        { iconTasks.launchers = launchers; }
        dockEdge
      ];
    }
    // lib.optionalAttrs (screen != null) { inherit screen; };
}
