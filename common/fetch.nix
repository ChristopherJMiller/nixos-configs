# fastfetch as a Pokédex entry for whichever host it runs on: the host's
# Pokémon beside a boxed readout, with its number in the top border and its
# types along the bottom. Run it with `fastfetch` or `neofetch`; sprites are
# rendered at build time.
colors:
{
  lib,
  pkgs,
  osConfig,
  ...
}:
let
  # Hostname -> Pokémon; the accent colors the icons, labels and name.
  pokedex = {
    rowlett = {
      name = "rowlet"; # the Pokémon has one t
      number = 722;
      types = [
        "grass"
        "flying"
      ];
      accent = colors.peach;
    };
    meloetta = {
      name = "meloetta"; # Aria Forme, pokeget's default
      number = 648;
      types = [
        "normal"
        "psychic"
      ];
      accent = colors.teal; # its hair, and the host's accent
    };
    wailmer = {
      name = "wailmer";
      number = 320;
      types = [ "water" ];
      accent = colors.blue;
    };
    celebi = {
      name = "celebi";
      number = 251;
      types = [
        "psychic"
        "grass"
      ];
      accent = colors.green;
    };
    # The VM gets the Pokémon made of code.
    devbox = {
      name = "porygon";
      number = 137;
      types = [ "normal" ];
      accent = colors.pink;
    };
  };
  # Ditto stands in on any host not listed above.
  entry =
    pokedex.${osConfig.networking.hostName} or {
      name = "ditto";
      number = 132;
      types = [ "normal" ];
      accent = colors.mauve;
    };
  typeColors = {
    grass = colors.green;
    flying = colors.lavender;
    water = colors.blue;
    psychic = colors.pink;
    normal = colors.subtext0;
  };

  # Columns between the box's side borders. A value wider than inner - 13
  # (39) runs over the right border.
  inner = 52;

  esc = builtins.fromJSON ''"\u001b"'';
  # fastfetch's {#...} placeholders take SGR parameters rather than hex, and
  # constants are printed raw, so they need the escape spelled out.
  rgb =
    hex:
    lib.concatMapStringsSep ";" (i: toString (lib.fromHexString (builtins.substring i 2 hex))) [
      1
      3
      5
    ];
  fg = hex: "{#38;2;${rgb hex}}";
  bold = hex: "{#1;38;2;${rgb hex}}";
  rawFg = hex: "${esc}[38;2;${rgb hex}m";
  rule = n: lib.strings.replicate n "─";
  padRight = n: s: s + lib.strings.replicate (n - lib.stringLength s) " ";

  # Rows draw both side borders first, then step back inside the box so the
  # key and value print over the blank middle; that keeps the right border
  # aligned whatever the value's length.
  frame = "${rawFg colors.surface2}│${lib.strings.replicate inner " "}│${esc}[${toString inner}D";
  row = icon: label: "{$1}${fg entry.accent}${icon}  ${padRight 9 label}";

  tag = "No.${lib.fixedWidthNumber 3 entry.number} ${lib.toUpper entry.name}";
  # The top border carries the Pokédex tag on its right, then returns to
  # just past the corner for the title to write user@host over the rule.
  topFrame = lib.concatStrings [
    (rawFg colors.surface2)
    "╭${rule (inner - lib.stringLength tag - 3)} "
    (rawFg colors.subtext0)
    "No.${lib.fixedWidthNumber 3 entry.number} "
    "${esc}[1m${rawFg entry.accent}${lib.toUpper entry.name}${esc}[22m"
    "${rawFg colors.surface2} ─╮"
    "${esc}[${toString (inner + 1)}D"
  ];

  divider = label: {
    type = "custom";
    format = "${fg colors.surface2}├─ ${fg colors.subtext0}${label} ${fg colors.surface2}${
      rule (inner - lib.stringLength label - 3)
    }┤";
  };

  # " · " is three columns but five bytes, so measure with a stand-in.
  typesWidth = lib.stringLength (lib.concatStringsSep " + " entry.types);
  types = lib.concatMapStringsSep "${fg colors.overlay0} · " (
    t: "${fg typeColors.${t}}${t}"
  ) entry.types;
  bottom = {
    type = "custom";
    format = "${fg colors.surface2}╰─ ${types} ${fg colors.surface2}${rule (inner - typesWidth - 3)}╯";
  };

  boxModules = [
    {
      type = "title";
      format = "{$2}${fg colors.surface2}─ ${bold entry.accent}{user-name}${fg colors.overlay0}@${bold entry.accent}{host-name} ";
    }
    {
      type = "os";
      key = row "" "os";
      format = "{pretty-name}";
    }
    {
      type = "kernel";
      key = row "" "kernel";
      format = "{release}";
    }
    {
      type = "uptime";
      key = row "󰅐" "uptime";
    }
    {
      type = "packages";
      key = row "󰏖" "pkgs";
      format = "{nix-system} system · {nix-user} user{?flatpak-all} · {flatpak-all} flatpak{?}";
    }
    (divider "hardware")
    {
      type = "host";
      key = row "󰍹" "host";
      format = "{name:39}";
    }
    {
      type = "cpu";
      key = row "󰻠" "cpu";
      format = "{name:33} ({cores-logical})";
    }
    {
      type = "gpu";
      key = row "󰢮" "gpu";
      format = "{name:39}";
    }
    {
      type = "memory";
      key = row "󰍛" "memory";
      format = "{percentage-bar}  {used} / {total}";
    }
    {
      type = "disk";
      key = row "󰋊" "disk";
      folders = "/";
      format = "{size-percentage-bar}  {size-used} / {size-total}";
    }
    {
      type = "battery";
      key = row "󰁹" "battery";
      format = "{capacity-bar}  {capacity} · {status}";
    }
    (divider "desktop")
    {
      # Not the DE module: detecting the Plasma version costs ~200ms.
      type = "wm";
      key = row "" "wm";
      detectPlugin = false;
      format = "{pretty-name} ({protocol-name})";
    }
    {
      type = "terminal";
      key = row "" "term";
      format = "{pretty-name} {version}";
    }
    {
      type = "shell";
      key = row "" "shell";
      format = "{pretty-name} {version}";
    }
    bottom
  ];

  # pokeget draws the sprite in half blocks. fastfetch can't center a logo,
  # so blank lines on top center it against the box.
  logo = pkgs.runCommand "fastfetch-${entry.name}" { nativeBuildInputs = [ pkgs.pokeget-rs ]; } ''
    mkdir $out
    pokeget ${entry.name} --hide-name > sprite
    height=$(wc -l < sprite)
    for ((i = 0; i < (${toString (builtins.length boxModules)} - height) / 2; i++)); do
      echo >> $out/sprite
    done
    cat sprite >> $out/sprite
  '';
in
{
  programs.fastfetch = {
    enable = true;
    settings = {
      logo = {
        type = "file-raw";
        source = "${logo}/sprite";
        padding = {
          left = 2;
          right = 3;
        };
      };
      display = {
        separator = "";
        brightColor = false;
        # Clip at the window edge rather than wrapping into the box.
        disableLinewrap = true;
        constants = [
          frame
          topFrame
        ];
        color.output = colors.text;
        size.ndigits = 1;
        # HP bars: green, then yellow past half, red past 80%.
        bar = {
          char = {
            elapsed = "━";
            total = "━";
          };
          border = {
            left = "";
            right = "";
          };
          color.total = colors.surface1;
          width = 12;
        };
        percent = {
          # The bar placeholders stay empty unless "bar" is listed, and
          # monochrome colors the whole bar by level, like an HP bar.
          type = [
            "bar"
            "bar-monochrome"
            "num"
            "num-color"
          ];
          color = {
            green = colors.green;
            yellow = colors.yellow;
            red = colors.red;
          };
        };
      };
      modules = boxModules ++ [
        "break"
        {
          type = "colors";
          symbol = "circle";
          paddingLeft = 2;
        }
      ];
    };
  };

  home.shellAliases.neofetch = "fastfetch";
}
