{ config, lib, pkgs, ... }:

{
  # fleet.theme.accent: per-host Catppuccin accent (default mauve).
  imports = [ ./theme ];

  # Enable networking
  networking.networkmanager.enable = true;
  systemd.services.NetworkManager-wait-online.enable = false;

  # Home LAN hosts that don't run tailscale themselves. Static DHCP
  # reservations on the router, reached from anywhere over the tailnet through
  # the `vyos` node's per-host /32 subnet routes (luma-homeops
  # router/README.md "Tailscale") — so needs --accept-routes on Linux.
  networking.hosts = {
    "192.168.0.2" = [ "kvm" ]; # ONE KVM wired to the Mac Studio (web UI, https)
    "192.168.0.3" = [ "mac-studio" ]; # the Mac itself (Screen Sharing / VNC)
  };

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # If you want to use JACK applications, uncomment this
    # jack.enable = true;

    # Discord's voice engine writes the system mic volume (its webrtc log
    # shows SetMicrophoneVolume(255), i.e. 100%, at every engine start, and
    # its AGC may keep adjusting it), which drags the mic level around for
    # every other app. Upstream pipewire-pulse ships this exact
    # quirk commented out; under nixpkgs' FHS wrapper the binary is
    # `.Discord-wrapped`, not `Discord`. Discord's AGC still applies its own
    # digital gain — it just can't touch the device anymore.
    extraConfig.pipewire-pulse."50-discord-mic-volume" = {
      "pulse.rules" = [
        {
          matches = [
            { "application.process.binary" = ".Discord-wrapped"; }
            { "application.process.binary" = "Discord"; }
          ];
          actions = {
            quirks = [ "block-source-volume" ];
          };
        }
      ];
    };

    # Bluetooth audio configuration
    wireplumber = {
      enable = true;
      extraConfig = {
        "10-bluez" = {
          "monitor.bluez.properties" = {
            "bluez5.enable-sbc-xq" = true;
            "bluez5.enable-msbc" = true;
            "bluez5.enable-hw-volume" = true;
            # Classic Bluetooth headset roles (HSP/HFP) + A2DP + LE Audio (BAP)
            "bluez5.headset-roles" = [ "hsp_hs" "hsp_ag" "hfp_hf" "hfp_ag" ];
            # Re-enable LE Audio (BAP) with patched BlueZ that fixes Galaxy Buds3 Pro
            # Include both bap_sink and bap_source for full LE Audio support
            "bluez5.roles" = [ "hsp_hs" "hsp_ag" "hfp_hf" "hfp_ag" "a2dp_sink" "a2dp_source" "bap_sink" "bap_source" ];
            # Include lc3 codec for LE Audio support (Galaxy Buds3 Pro)
            "bluez5.codecs" = [ "sbc" "sbc_xq" "aac" "ldac" "aptx" "aptx_hd" "aptx_ll" "lc3" ];
          };
        };
        # Auto-switch to bluetooth when connected
        "11-bluetooth-policy" = {
          "wireplumber.settings" = {
            "bluetooth.autoswitch-to-headset-profile" = false;
          };
          "monitor.bluez.rules" = [
            {
              matches = [
                {
                  "device.name" = "~bluez_card.*";
                }
              ];
              actions = {
                update-props = {
                  "bluez5.auto-connect" = [ "a2dp_sink" "bap_sink" ];
                  "bluez5.hw-volume" = [ "a2dp_sink" "bap_sink" ];
                  # Force bap-duplex profile for LE Audio devices (Galaxy Buds3 Pro)
                  # Note: profile name is "bap-duplex", not "bap-sink"
                  "device.profile" = "bap-duplex";
                };
              };
            }
          ];
        };
        # Auto-switch to Bluetooth sink when connected (higher priority)
        "13-bluetooth-default-sink" = {
          "monitor.bluez.rules" = [
            {
              matches = [
                {
                  "node.name" = "~bluez_output.*";
                }
              ];
              actions = {
                update-props = {
                  # Higher priority than laptop speakers (default ~1000)
                  # This makes Bluetooth become default sink when connected
                  "priority.driver" = 2000;
                  "priority.session" = 2000;
                };
              };
            }
          ];
        };
      };
    };
  };

  # Nix Garbage Collection
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # Nix Storage Optimization
  nix.optimise.automatic = true;
  nix.optimise.dates = [ "daily" ];

  # Allow flakes to configure substituters (for project-level binary caches)
  nix.settings.trusted-users = [ "@wheel" ];
  nix.settings.accept-flake-config = true;

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    # Networking Tools
    wget
    curl

    # Git
    git
    git-lfs

    # System Tools
    efibootmgr
    btop
    fastfetch
    eza

    # Keyboard Utils
    qmk
    qmk-udev-rules
    via

    # Bluetooth codecs for PipeWire
    sbc
    fdk_aac

    # Patched Plasma volume applet: no longer wakes every audio device when
    # the popup opens, and lists the default device first (see
    # ../packages/plasma-pa-patched). The plasma6 module always installs stock
    # plasma-pa when pipewire-pulse is on and can't exclude it, so hiPrio makes
    # the patched files win in the system profile. An overlay would also
    # rebuild plasma-desktop and kdeplasma-addons, which reference plasma-pa.
    (lib.hiPrio (callPackage ../packages/plasma-pa-patched { }))
  ];

  services.udev.packages = [ pkgs.via ];

  programs.neovim = {
    enable = true;
    viAlias = true;
    vimAlias = true;
  };

  environment.variables.EDITOR = "nvim";

  programs.zsh.enable = true;
  programs.zsh.shellAliases = {
    nixr = "sudo nixos-rebuild switch --flake ~/nixos";
    nixu = "nix flake update --flake ~/nixos --commit-lock-file && nixr";
    # Bump the pinned ChatGPT + Claude desktop .debs (packages/*/source.json).
    nixuc = "~/nixos/packages/update-desktop-debs.sh && git -C ~/nixos commit -q -m 'desktop apps: bump .debs' -- packages/claude-desktop/source.json packages/chatgpt-desktop/source.json; nixr";
    nixs = "nix-shell";
    nixclean = "sudo nix-collect-garbage -d";
    nixrepair = "sudo nix-store --verify --check-contents --repair";
    kdereload = "systemctl --user restart plasma-plasmashell.service";
    nixrk = "nixr && kdereload";
    htop = "btop";
    ls = "eza";
  };

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
    # Keep unlocked GPG and SSH keys cached for a day, both idle and absolute
    # (gpg-agent defaults: 10 min / 30 min idle, 2 h max).
    settings = {
      default-cache-ttl = 86400;
      default-cache-ttl-ssh = 86400;
      max-cache-ttl = 86400;
      max-cache-ttl-ssh = 86400;
    };
  };

  # mosh: resilient remote shells for flaky/roaming links (plane wifi, phone
  # tethering, tailnet). Enabled fleet-wide so every host is both a server (you
  # can reach it) and a client (it can reach the others); the module also opens
  # mosh's UDP range (60000-61000). mosh-server only starts after an
  # authenticated SSH handshake and ignores unkeyed packets, so the open range
  # is safe. Pair with tmux for persistence across a full drop — the `rtmux`
  # helper (common/zsh.nix) wraps `mosh <host> -- tmux new -A -s <session>`.
  programs.mosh.enable = true;

  # Enable Nix Flakes
  nix = {
    package = pkgs.nixVersions.stable;
    settings.experimental-features = [ "nix-command" "flakes" ];
  };

  # Standard Fonts
  fonts = {
    packages = with pkgs; [
      material-design-icons
      font-awesome
      noto-fonts
      noto-fonts-color-emoji
      source-sans
      nerd-fonts.fira-code
      nerd-fonts.jetbrains-mono
      nerd-fonts.hack
    ];

    fontconfig.defaultFonts = {
      serif = [ "Noto Serif" "Noto Color Emoji" ];
      sansSerif = [ "Noto Sans" "Noto Color Emoji" ];
      monospace = [ "Hack Nerd Font" "Noto Color Emoji" ];
      emoji = [ "Noto Color Emoji" ];
    };
  };
}
