{
  config,
  pkgs,
  lib,
  customPackages,
  ...
}:

{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix

    # Include Common Configuration Options
    ../../common/configuration.nix
    ../../common/sddm-avatar.nix
    ../../common/cowork.nix
    ../../common/ipad-display.nix

    # Webcam image defaults + on-demand enhanced virtual camera
    ./webcam.nix
  ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.supportedFilesystems = [
    "ext4"
    "exfat"
    "fat32"
    "ntfs"
    "zfs"
  ];
  boot.zfs.forceImportRoot = false;

  # Systemd-boot lets you mash the space bar to select a boot entry
  # when timeout is set to 0
  boot.loader.timeout = 0;

  # Fix S2idle and AMD GPU suspend issues
  # Based on Framework 13 AMD 7640U community fixes
  boot.kernelParams = [
    "amd_pstate=active" # Use active AMD P-state driver for better power management
    "amdgpu.runpm=1" # Enable runtime PM for AMD GPU
    "amdgpu.dcdebugmask=0x10" # Reduce GPU debug logging (helps with black screens)
    "pcie_aspm=off" # Fix suspend/resume crashes on Framework AMD (kernel 6.12.x)
    "rtc_cmos.use_acpi_alarm=1" # Better RTC handling for S2idle
  ];

  networking.hostId = "f5ae0848";

  networking.hostName = "celebi"; # Define your hostname.

  networking.hosts = {
    "127.0.0.1" = [
      "kanidm.hearth.local"
      "api.hearth.local"
      "chat.hearth.local"
      "cloud.hearth.local"
      "grafana.hearth.local"
      "cache.hearth.local"
    ];
  };

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Enable networking with iwd backend (better driver for some routers)
  networking.networkmanager = {
    enable = true;
    wifi.backend = "iwd";
  };
  systemd.services.NetworkManager-wait-online.enable = false;

  # iwd WiFi backend settings
  networking.wireless.iwd = {
    enable = true;
    settings = {
      General = {
        EnableNetworkConfiguration = false; # Let NetworkManager handle IPs
      };
      Network = {
        EnableIPv6 = true;
      };
      # A BSS that fails to connect is skipped for InitialTimeout. The 60s
      # default is shorter than iwd's roam-scan cadence, so a hung radio
      # (e.g. one band of a dual-band router ignoring auth) gets retried every
      # few minutes, and each attempt drops the working link. Multiplier never
      # escalates in practice: expired entries are pruned before re-adding.
      # Manual connects still fall back to a blocked BSS if it's the only one.
      Blacklist = {
        InitialTimeout = 3600;
      };
    };
  };

  # Set timezone to be automatic
  services.automatic-timezoned.enable = true;
  services.geoclue2.geoProviderUrl = "https://api.beacondb.net/v1/geolocate";

  # Delay time sync until network online
  systemd.services.systemd-timesyncd.wantedBy = [ "network-online.target" ];

  # Enable the X11 windowing system.
  services.xserver.enable = true;

  # Enable the KDE Plasma Desktop Environment.
  services.displayManager = {
    sddm.enable = true;
    sddm.wayland.enable = true;
    sddm.wayland.compositor = "kwin";
    defaultSession = "plasma";
    # Catppuccin Macchiato Mauve login (package below), on the desktop
    # wallpaper with the Bibata cursor.
    sddm.theme = "catppuccin-macchiato-mauve";
    sddm.settings.Theme = {
      CursorTheme = "Bibata-Modern-Classic";
      CursorSize = 20;
    };
  };

  services.desktopManager.plasma6.enable = true;

  # Enable Fingerprint Daemon
  services.fprintd.enable = true;
  # Disable fprint for login PAM service to
  # disable fingerprint authentication for login
  # which fixes interactions between SDDM-KDE handoff
  # and KWallet Authentication.
  security.pam.services.login.fprintAuth = false;

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  nixpkgs.config.allowUnfree = true;

  # Power Management
  # Power-profiles-daemon for better AMD GPU suspends
  powerManagement.enable = true;
  services.power-profiles-daemon.enable = true;
  services.tlp.enable = false;
  services.thermald.enable = true;

  # Framework-specific features
  # Enables EC control for battery charge limits, privacy switches, LEDs
  hardware.framework.enableKmod = true;

  # Firmware updates via fwupd (automatically enabled by nixos-hardware module)
  # Use 'fwupdmgr update' to check for and install firmware updates

  # Battery charge limit (OS-level, independent of BIOS setting)
  # Note: BIOS setting takes precedence, but OS setting is useful for runtime control
  # Set to desired percentage (e.g., 80 for 80% max charge)
  systemd.services.battery-charge-threshold = {
    description = "Set battery charge threshold";
    wantedBy = [
      "multi-user.target"
      "post-resume.target"
    ];
    after = [
      "multi-user.target"
      "post-resume.target"
    ];
    startLimitBurst = 5;
    startLimitIntervalSec = 1;
    serviceConfig = {
      Type = "oneshot";
      Restart = "on-failure";
      ExecStart = "${pkgs.bash}/bin/bash -c 'echo 80 > /sys/class/power_supply/BAT1/charge_control_end_threshold'";
    };
  };

  # Bluetooth Support with patched BlueZ for Galaxy Buds3 Pro
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    # Use patched BlueZ with Galaxy Buds3 Pro metadata_context fix
    package = (customPackages pkgs).bluez-patched;
    settings = {
      General = {
        # Enable experimental features for LE Audio support (LC3 codec, BAP profile)
        Experimental = true;
        # Kernel experimental UUID for LE Audio ISO socket support
        # Required for Galaxy Buds3 Pro and other LE Audio devices
        KernelExperimental = "6fbaf188-05e0-496a-9885-d6ddfdb4e03e";
        FastConnectable = true;
      };
      Policy = {
        AutoEnable = true;
      };
    };
  };

  # GPU Support
  # "displaylink" adds the unfree DisplayLink userspace driver + evdi kernel module
  # + udev rules, needed for USB-attached displays through the hub.
  services.xserver.videoDrivers = [
    "amdgpu"
    "displaylink"
    "modesetting"
  ];
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  # Load evdi (the DisplayLink virtual DRM driver) early so the hub is detected
  # immediately on plug-in instead of waiting for first hotplug.
  boot.extraModulePackages = [ config.boot.kernelPackages.evdi ];
  boot.initrd.kernelModules = [ "evdi" ];

  # KDE Plasma 6 Wayland needs DisplayLinkManager running constantly (not the
  # hotplug-triggered dlm.service that ships with the displaylink module).
  # Source: nixos.wiki/wiki/DisplayLink — KDE Plasma section.
  # Disable dlm to avoid two DisplayLinkManager processes fighting over /tmp/PmMessagesPort_*.
  systemd.services.dlm.enable = false;
  systemd.services.displaylink-server = {
    enable = true;
    requires = [ "systemd-udevd.service" ];
    after = [ "systemd-udevd.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs.displaylink}/bin/DisplayLinkManager";
      User = "root";
      Group = "root";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
  environment.variables.KWIN_DRM_PREFER_COLOR_DEPTH = "24";

  # Enable CUPS to print documents.
  services.printing.enable = true;

  services.flatpak.enable = true;

  # Chromium policies (/etc/chromium/policies/managed), covering every
  # profile: the everyday one and Xbox Cloud Gaming's (packages/xbox-cloud-gaming).
  # The package itself comes from home.nix; this only writes policy files.
  programs.chromium = {
    enable = true;
    extraOpts = {
      # Firefox is the default browser; never ask to take over.
      DefaultBrowserSettingEnabled = false;
      # Quit with the last window instead of lingering in the background.
      BackgroundModeEnabled = false;
      PromotionalTabsEnabled = false;
      MetricsReportingEnabled = false;
      # Privacy Sandbox ad APIs off, without the consent prompt.
      PrivacySandboxPromptEnabled = false;
      PrivacySandboxAdTopicsEnabled = false;
      PrivacySandboxSiteEnabledAdsEnabled = false;
      PrivacySandboxAdMeasurementEnabled = false;
    };
  };

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.chris = {
    isNormalUser = true;
    description = "Chris";
    extraGroups = [
      "scanner"
      "lp"
      "networkmanager"
      "wheel"
      "docker"
      "ydotool"
      "usbmux"
    ];
    shell = pkgs.zsh;
    # Same identity the devbox guest trusts (common/devbox/guest.nix): the
    # ed25519 key in rowlett's gpg-agent. Public half only; sudo still needs
    # the password.
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICHR4q3amhKDhCF6+xa3oTXJX2ycN503+cEo/gpnOkFt git@chrismiller.xyz"
    ];
  };

  programs.gnupg.agent.pinentryPackage = pkgs.pinentry-qt;

  # Show typing feedback and identify the host and target user when sudo
  # asks for a password. Authentication requirements stay at their defaults.
  security.sudo.extraConfig = ''
    Defaults:chris pwfeedback,passprompt="[sudo %u@%h -> %U] Password for %p: "
  '';

  # List services that you want to enable:

  programs.nix-ld.enable = true;
  programs.ydotool.enable = true;

  # Scanner support (SANE) for digitising source documents — see
  # ../../common/genealogy.nix, which installs simple-scan + OCR tooling.
  # sane-airscan covers modern driverless network scanners (eSCL/WSD);
  # USB devices come from the default backends plus the udev rules this
  # option installs. Chris is in the "scanner" and "lp" groups above so the
  # devices are reachable without root.
  hardware.sane.enable = true;
  hardware.sane.extraBackends = [ pkgs.sane-airscan ];

  # RDP clients for reaching the `devbox` microVM on rowlett over Tailscale.
  # freerdp = xfreerdp (scriptable CLI, full text+image clipboard); remmina =
  # GUI with saved connections. KRDC is already available via Plasma.
  environment.systemPackages = with pkgs; [
    freerdp
    remmina

    # KWin effects for the glass look (enabled and tuned in ./plasma.nix):
    # Better Blur DX or Glass (pick in ./plasma.nix) replaces the stock blur.
    # Both are built against this system's KWin and only load into that
    # exact version, so a KWin bump needs a relogin after the switch.
    (customPackages pkgs).better-blur-dx
    (customPackages pkgs).kwin-glass
    # Glass Qt app style, selected in ./plasma.nix.
    (customPackages pkgs).glass-style
    # Darkly, for its window decoration (Breeze-style buttons, blurred title bar).
    darkly

    # Draws the translucent panel backgrounds (configured per panel in
    # ./plasma.nix); its blur-behind needs the bundled QML plugin, so it goes
    # here rather than in the user profile.
    plasma-panel-colorizer

    # Login screen and cursor; both need to be system-wide for SDDM to see
    # them. The cursor is also set for the Plasma session in ./plasma.nix.
    (catppuccin-sddm.override {
      flavor = "macchiato";
      accent = "mauve";
      font = "Atkinson Hyperlegible Next";
      fontSize = "11";
      background = "${./wallpaper.png}";
      loginBackground = true;
      userIcon = true;
    })
    bibata-cursors
  ];

  # Atkinson Hyperlegible Next (Braille Institute, built so look-alike
  # letters stay distinct) as the UI and default sans font, ahead of the
  # shared Noto Sans → Noto Color Emoji fallback chain, which supplies emoji
  # and anything else it lacks. Must match uiFont in ./plasma.nix.
  fonts.packages = [ pkgs.atkinson-hyperlegible-next ];
  fonts.fontconfig.defaultFonts.sansSerif = lib.mkBefore [ "Atkinson Hyperlegible Next" ];

  # SSH: keys only, and only over the tailnet. celebi is a travelling laptop —
  # NixOS's default (password auth, port 22 opened on every interface) left it
  # answering password guesses on whatever hotel/café network it joined.
  # Lockout recovery is the laptop's own keyboard.
  services.openssh = {
    enable = true;
    openFirewall = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 22 ];

  services.tailscale.enable = true;
  # Use the vyos router's subnet routes (kvm, mac-studio — common/configuration.nix).
  # chris is the operator, so the tailnet menu can switch tailscale on/off and
  # pick exit nodes without sudo.
  services.tailscale.extraSetFlags = [
    "--accept-routes"
    "--operator=chris"
  ];

  services.mullvad-vpn = {
    enable = true;
    package = pkgs.mullvad-vpn;
  };

  security.pam.services.kwallet = {
    name = "kwallet";
    enableKwallet = true;
  };

  # Enable Docker
  virtualisation.docker = {
    enable = true;
    enableOnBoot = false;
    autoPrune = {
      enable = true;
    };
    rootless = {
      enable = true;
      setSocketVariable = true;
    };
    daemon.settings = {
      features = {
        buildkit = true;
      };
    };
  };

  # Mount binderfs for Redroid (Android-in-Docker) emulator containers.
  # Kernel has CONFIG_ANDROID_BINDER_IPC=y and CONFIG_ANDROID_BINDERFS=y built-in.
  # Redroid needs this to provide binder IPC inside containers.
  fileSystems."/dev/binderfs" = {
    device = "binderfs";
    fsType = "binder";
    options = [
      "nosuid"
      "nodev"
      "noexec"
    ];
  };

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # VPN-friendly networking defaults.
  # Without these, any non-trivial WireGuard tunnel (wg-quick configs,
  # Mullvad, ad-hoc dev VPNs) will handshake successfully but silently drop
  # return traffic because strict rpfilter rejects decrypted packets whose
  # src IP doesn't match the kernel FIB's expected interface.
  networking.firewall.checkReversePath = "loose";

  # systemd-resolved so per-interface DNS (resolvectl dns <iface> <ip>) works
  # cleanly. Without it, wg-quick's `DNS = ...` line is silently a no-op on
  # NixOS (nixpkgs#139526) and Mullvad DNS is hit-or-miss.
  services.resolved = {
    enable = true;
    # Last-resort resolvers so the box keeps DNS when every tunnel is down
    # or a tunnel pushed a private resolver that is unreachable.
    settings.Resolve.FallbackDNS = [
      "1.1.1.1"
      "9.9.9.9"
    ];
  };

  # Make USB-tethered phone hotspots a low-priority default route so wifi
  # wins when both are up. Regular wired ethernet (docks, onboard NICs) is
  # unaffected because systemd's predictable naming only appends "u<N>" for
  # USB-attached network devices.
  networking.networkmanager.settings = {
    "connection-usb-tether-low-priority" = {
      match-device = "interface-name:enp*u*";
      "ipv4.route-metric" = 700;
      "ipv6.route-metric" = 700;
    };

    # Ignore DHCP-provided resolvers (some routers, e.g. 192.168.18.1, drop
    # ~1/3 of queries -> intermittent SERVFAIL). resolved's FallbackDNS is NOT
    # failover -- it only fires when zero links have DNS -- so a flaky uplink
    # resolver isn't covered. NM global DNS overrides per-connection (DHCP) DNS
    # and pushes these two reliable upstreams to resolved instead. The dns
    # backend stays systemd-resolved (set by the NixOS module), so the stub and
    # per-interface/tunnel split-DNS are unaffected.
    "global-dns-domain-*" = {
      servers = "1.1.1.1,9.9.9.9";
    };
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "24.11"; # Did you read the comment?
}
