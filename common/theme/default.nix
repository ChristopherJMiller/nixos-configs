# Per-host accent for the fleet's Catppuccin Macchiato theming. One NixOS
# option, so the system side (the SDDM login theme) and home-manager (via
# osConfig) read the same value: celebi and wailmer keep the default mauve,
# rowlett is teal (Miku), the devbox VM green. Each host's accent also tells
# its remote sessions apart at a glance.
{ lib, ... }:

{
  options.fleet.theme.accent = lib.mkOption {
    type = lib.types.enum [
      "rosewater"
      "flamingo"
      "pink"
      "mauve"
      "red"
      "maroon"
      "peach"
      "yellow"
      "green"
      "teal"
      "sky"
      "sapphire"
      "blue"
      "lavender"
    ];
    default = "mauve";
    description = "Catppuccin Macchiato accent this host's themes use.";
  };
}
