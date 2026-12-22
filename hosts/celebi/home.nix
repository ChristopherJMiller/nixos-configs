pkgs-unstable:

{
  config,
  lib,
  pkgs,
  customPackages,
  osConfig,
  ...
}:

let
  stable-pkgs = with pkgs; [
    # Social (Spotify comes from programs.spicetify in common/desktop/app-themes.nix)
    telegram-desktop
    signal-desktop
    mumble
    steam
    slack
    zoom-us

    # Creative
    # GIMP is provided via the `photogimp` custom package (Photoshop-like
    # config overlay on gimp-with-plugins); see packages/photogimp.
    kdePackages.kdenlive
    pkgsRocm.blender # HIP (AMD GPU) Cycles; blender-hip was removed in 26.05
    # Photo triage (SD card culling): mark images with 1-9 while browsing,
    # then batch move/delete by mark. Handles large dirs and RAW files
    # better than gwenview.
    geeqie
    vlc
    notion-app-enhanced
    calibre

    # Office
    libreoffice-qt6-fresh
    hunspell
    hunspellDicts.en_US

    # archives
    zip
    xz
    unzip
    p7zip

    # utils
    ripgrep # recursively searches directories for a regex pattern
    jq # A lightweight and flexible command-line JSON processor
    yq-go # yaml processer https://github.com/mikefarah/yq
    fzf # A command-line fuzzy finder
    kubectl
    k9s
    git-crypt
    kubeseal
    ffmpeg
    sox
    zfs
    imwheel
    xclip

    # Virtualization
    qemu
    quickemu
    spice
    spice-vdagent

    # networking tools
    mtr # A network diagnostic tool
    iperf3
    dnsutils # `dig` + `nslookup`
    ldns # replacement of `dig`, it provide the command `drill`
    aria2 # A lightweight multi-protocol & multi-source command-line download utility
    socat # replacement of openbsd-netcat
    nmap # A utility for network discovery and security auditing
    ipcalc # it is a calculator for the IPv4/v6 addresses
    chromium
    remmina
    gh
    strawberry

    # misc
    cowsay
    file
    which
    tree
    gnused
    gnutar
    gawk
    zstd
    gnupg

    rustup
    stm32cubemx
    stm32flash
    stlink
    dfu-util
    platformio
    openocd
    espflash

    # Games
    prismlauncher
    jdk25
    runelite

    # nix related
    #
    # it provides the command `nom` works just like `nix
    # with more details log output
    nix-output-monitor

    # productivity
    glow # markdown previewer in terminal
    kdePackages.kate
    transmission_4-qt

    # btop/htop included as common system package
    iotop # io monitoring
    iftop # network monitoring
    radeontop # gpu monitoring

    # system call monitoring
    strace # system call monitoring
    ltrace # library call monitoring
    lsof # list open files

    # system tools
    minikube
    sysstat
    lm_sensors # for `sensors` command
    ethtool
    pciutils # lspci
    usbutils # lsusb
    nixfmt

  ];

  # Discord (with Vencord) comes from common/desktop/discord.nix.
  unstable-pkgs = with pkgs-unstable; [
    github-copilot-cli
    immich-cli
  ];

  # ardour-mcp is excluded on celebi (Framework 13 laptop); it is only used on
  # desktop hosts with the MCP HTTP control surface.
  #
  # calibre-acsm is excluded from the generic package list because it isn't a
  # runnable program — it's a Calibre plugin zip installed via an activation
  # script (see below). Referencing it here by name keeps the zip out of the
  # user profile's share dir.
  custom-pkgs = builtins.attrValues (
    builtins.removeAttrs (customPackages pkgs) [
      "ardour-mcp"
      "calibre-acsm"
    ]
  );

  # Xbox Cloud Gaming launcher (dedicated Chromium profile + Better xCloud).
  # Called here rather than in customPackages so it stays celebi-only.
  xbox-cloud-gaming = pkgs.callPackage ../../packages/xbox-cloud-gaming { };

  # Calibre ACSM plugin: on import of an Adobe `.acsm` token, fulfills the book
  # and strips ADEPT DRM using native libgourou tools (no bundled oscrypto, so
  # it actually works on NixOS). See packages/calibre-acsm/.
  calibre-acsm = (customPackages pkgs).calibre-acsm;

  claude-code-config = import ../../common/claude-code.nix pkgs-unstable;
  fastmail = import ../../common/fastmail.nix {
    inherit (osConfig.fleet.theme) accent;
    inherit pkgs;
    inherit (customPackages pkgs) betterbird;
  };
  webdav-sync = import ../../common/webdav-sync.nix { inherit pkgs; };
  galaxy-b2 = import ../../common/galaxy-b2-mounts.nix { inherit pkgs; };
  ipad-display = import ../../common/ipad-display-home.nix { inherit pkgs; };
  genealogy = import ../../common/genealogy.nix { inherit pkgs; };
in
{
  imports = [
    ../../common/obsidian.nix
    ../../common/git.nix
    ../../common/remmina.nix
    ../../common/terminal.nix
    (import ../../common/ai-tools.nix pkgs-unstable)
    ./plasma.nix
    (import ../../common/desktop/app-themes.nix pkgs-unstable)
    (import ../../common/desktop/discord.nix pkgs-unstable)
    # PS3 games through RPCS3, each with its own launcher (see common/ps3/).
    # Also on rowlett. A host that already has the disc image (e.g. copied
    # from another machine) can skip the ~20 GB torrent by seeding the store:
    # rename the file to the iso derivation's name and run
    # `nix-store --add-fixed sha1 <file>` (see fetchMinerva in lib.nix).
    ../../common/ps3
    ../../common/ps3/lbp2.nix
  ];

  programs.ps3.enable = true;

  home.username = "chris";
  home.homeDirectory = "/home/chris";

  # link the configuration file in current directory to the specified location in home directory
  # home.file.".config/i3/wallpaper.jpg".source = ./wallpaper.jpg;

  home.file.".face.icon".source = ../../common/icon.png;
  home.file.".local/bin/chrome".source = "${pkgs.chromium}/bin/chromium";
  home.file.".local/bin/ipad-display" = ipad-display.script.".local/bin/ipad-display";
  home.file.".config/libreoffice/user/config/catppuccin-macchiato-mauve.soc".source =
    ../../common/catppuccin-macchiato-mauve.soc;

  # link all files in `./scripts` to `~/.config/i3/scripts`
  # home.file.".config/i3/scripts" = {
  #   source = ./scripts;
  #   recursive = true;   # link recursively
  #   executable = true;  # make all files executable
  # };

  # encode the file content in nix configuration file directly
  # home.file.".xxx".text = ''
  #     xxx
  # '';

  # set cursor size and dpi for 4k monitor
  xresources.properties = {
    "Xcursor.size" = 32;
    "Xft.dpi" = 172;
  };

  # git config (no signing, SSH preferred) lives in ../../common/git.nix.

  # Packages that should be installed to the user profile.
  home.packages =
    stable-pkgs
    ++ unstable-pkgs
    ++ custom-pkgs
    ++ ipad-display.packages
    ++ genealogy.packages
    ++ [
      claude-code-config.package
      webdav-sync.package
      xbox-cloud-gaming
      # Native ADEPT tools (acsmdownloader / adept_activate / adept_remove) the
      # Calibre ACSM plugin drives — also on $PATH for manual fulfillment.
      calibre-acsm.adeptTools
    ];

  # Install/refresh the Calibre ACSM plugin. Calibre keeps plugins as a copy
  # inside ~/.config/calibre (imperative state), so we (re)install with
  # calibre-customize whenever the built zip's store path changes — recorded in
  # a marker file to keep ordinary rebuilds fast. A failure only warns; it must
  # not abort the whole home-manager switch.
  home.activation.calibreAcsmPlugin = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    pluginZip="${calibre-acsm}/${calibre-acsm.pluginZip}"
    marker="$HOME/.config/calibre/.acsm-plugin-nix-path"
    if [ "$(cat "$marker" 2>/dev/null || true)" != "$pluginZip" ]; then
      run echo "Installing Calibre plugin: ${calibre-acsm.pluginName}"
      run ${pkgs.calibre}/bin/calibre-customize -r "${calibre-acsm.pluginName}" > /dev/null 2>&1 || true
      if run ${pkgs.calibre}/bin/calibre-customize -a "$pluginZip"; then
        run mkdir -p "$(dirname "$marker")"
        run sh -c "printf '%s' '$pluginZip' > '$marker'"
      else
        run echo "warning: failed to install the ${calibre-acsm.pluginName} Calibre plugin" >&2
      fi
    fi
  '';

  # Flatpak configuration
  services.flatpak.packages = [
    "org.vinegarhq.Sober"
    "org.vinegarhq.Vinegar"
  ];

  # Geeqie under "photo" in vicinae, which matches Keywords and Categories but
  # not GenericName ("Image Viewer"). Same desktop ID in XDG_DATA_HOME, so it
  # shadows the package's entry (mime associations and translations kept)
  # rather than adding a second one.
  xdg.dataFile."applications/org.geeqie.Geeqie.desktop".source =
    pkgs.runCommandLocal "geeqie-photo-keywords.desktop" { } ''
      sed 's/^Keywords=/Keywords=Photo;Photos;Cull;Culling;SD Card;Camera;/' \
        ${pkgs.geeqie}/share/applications/org.geeqie.Geeqie.desktop > $out
      grep -q '^Keywords=Photo;' $out
    '';

  # Desktop entry for Sober (Flatpak)
  xdg.desktopEntries.sober = {
    name = "Sober";
    genericName = "Roblox Player";
    comment = "Play Roblox on Linux";
    exec = "flatpak run org.vinegarhq.Sober %u";
    icon = "org.vinegarhq.Sober";
    terminal = false;
    type = "Application";
    categories = [ "Game" ];
    mimeType = [
      "x-scheme-handler/roblox"
      "x-scheme-handler/roblox-player"
    ];
  };

  # Desktop entry for Vinegar (Flatpak)
  xdg.desktopEntries.vinegar = {
    name = "Vinegar";
    genericName = "Roblox Studio";
    comment = "Roblox Studio on Linux";
    exec = "flatpak run org.vinegarhq.Vinegar %u";
    icon = "org.vinegarhq.Vinegar";
    terminal = false;
    type = "Application";
    categories = [
      "Game"
      "Development"
    ];
  };

  programs.vscode = {
    enable = true;
    profiles.default.extensions =
      pkgs.vscode-utils.extensionsFromVscodeMarketplace [
        {
          name = "catppuccin-vsc";
          publisher = "Catppuccin";
          version = "3.14.0";
          sha256 = "90d405475821745245e172d6085815a5e5c267f5e21c6aff3b5889c964d3dc18";
        }
      ]
      ++ (import ../../common/vscode.nix pkgs).extensions;
    profiles.default.globalSnippets = (import ../../common/vscode.nix pkgs).globalSnippets;
  };

  # NOTE: ~/.claude/settings.json and ~/.claude/CLAUDE.md are intentionally
  # NOT managed here so they can be edited manually on this host.
  # (claude-code-config.files still available if you want to re-enable.)

  # Framework-specific zsh configuration
  programs.zsh = {
    shellAliases = {
      # Check for firmware updates after rebuild
      nixr-fw = "nixr && fwupdmgr refresh && fwupdmgr get-updates";
      # Firmware update command
      fw-update = "fwupdmgr refresh && fwupdmgr update";
    };
  };

  # Fastmail integration (email, calendar, contacts, files)
  accounts.email.accounts.fastmail = fastmail.emailAccount;
  accounts.calendar.accounts.fastmail = fastmail.calendarAccount;
  accounts.contact.accounts.fastmail = fastmail.contactAccount;
  programs.thunderbird = fastmail.thunderbird;
  xdg.desktopEntries.fastmail-files = fastmail.webdavDesktopEntry;

  # Fastmail WebDAV bidirectional sync (rclone bisync + inotify watcher)
  systemd.user.services.webdav-sync = webdav-sync.syncService;
  systemd.user.timers.webdav-sync = webdav-sync.syncTimer;
  systemd.user.services.webdav-watch = webdav-sync.watchService;

  # Read-only browsing of galaxy's B2 mirrors (family + personal archive).
  systemd.user.services.galaxy-family = galaxy-b2.family;
  systemd.user.services.galaxy-archive = galaxy-b2.archive;

  # Gramps Web for the genealogy MCP server. On demand: `gramps-mcp-local`
  # starts it and systemd reports it started only once the API answers.
  systemd.user.services.gramps-web = genealogy.grampsWebService;

  # iPad virtual display — started/stopped automatically by udev on plug/unplug
  systemd.user.services.ipad-display = ipad-display.displayService;

  # Built-in mic cleanup: EasyEffects runs the community Framework 13 mic
  # chain (80 Hz high-pass -> DeepFilterNet "Deep Noise Remover" -> voice EQ ->
  # compressor -> limiter) on the default input. Preset copied from
  # https://gist.github.com/rmeissn/43b171f548aec1428c95b652d1a3c950 (rev 3,
  # made for the Intel board, so the EQ may want tweaking by ear). It expects
  # the raw mic at ~35% input; at 100% the ALC295's Capture and Internal Mic
  # Boost both sit at +30 dB and the hiss swamps the denoiser. Turn off app
  # noise suppression (Discord Krisp etc.) to avoid double processing; keep
  # their echo cancellation on, this chain has none. 8.2.4 ignores the startup
  # preset flag (`preset` below) and restarts from its own saved copy of the
  # last-loaded preset, so after changing Framework-Mic.json (or on a fresh
  # profile) run `easyeffects -l Framework-Mic` once.
  services.easyeffects = {
    enable = true;
    preset = "Framework-Mic";
    extraPresets.Framework-Mic = lib.importJSON ./easyeffects/Framework-Mic.json;
  };

  # This value determines the home Manager release that your
  # configuration is compatible with. This helps avoid breakage
  # when a new home Manager release introduces backwards
  # incompatible changes.
  services.trayscale.enable = true;

  #
  # You can update home Manager without changing this value. See
  # the home Manager release notes for a list of state version
  # changes in each release.
  home.stateVersion = "24.11";

  # Let home Manager install and manage itself.
  programs.home-manager.enable = true;

  home.sessionVariables = {
    EDITOR = "nvim";
    BROWSER = "firefox";
    DELTA_PAGER = "less -R";
    XCURSOR_SIZE = "64";
  };
}
