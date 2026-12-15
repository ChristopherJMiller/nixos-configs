# meloetta: rowlett's successor (Ryzen 7 9800X3D, RX 6600 + Raphael iGPU,
# 2 TB NVMe for NixOS, 1 TB NVMe for Windows). Started as a copy of
# hosts/rowlett on 2026-12-12 and carries the same role: the desk machine,
# devbox host, xrdp target. Installed with nixos-anywhere + ./disko.nix.

{ config, lib, pkgs, ... }:

{
  imports = [
    # Glass desktop, system side (Catppuccin teal login, effects, fonts).
    ../../common/desktop/nixos.nix

    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    # Partitions and filesystems (nixos-anywhere formats from this).
    ./disko.nix
    # Prompts when the disk needs the YubiKey or the passphrase.
    ./disk-unlock.nix
    # After a Secure Boot change: notice, notify, `relink-tpm`.
    ./tpm-relink.nix

    # Include Common Configuration Options
    ../../common/configuration.nix
    ../../common/sddm-avatar.nix
    ../../common/cowork.nix

    # "Restart to Windows" (BootNext), from the local Plasma session only.
    ./windows-boot
  ];

  # Bootloader: lanzaboote, i.e. systemd-boot and unified kernel images
  # signed with meloetta's own Secure Boot keys. It writes systemd-boot to
  # the same path, so the firmware's "Linux Boot Manager" entry is unchanged.
  # The keys live in /var/lib/sbctl (root only) and are made on this machine:
  # the first switch with lanzaboote installs unsigned images and creates the
  # keys (generate-sb-keys), then prepare-sb-auto-enroll re-signs everything
  # and stages PK/KEK/db on the ESP. On the next boot systemd-boot writes them
  # into the firmware, which must still be in Setup Mode. Microsoft's keys
  # (2011 and 2023 CAs) go in alongside: Windows' boot manager and the
  # RX 6600's option ROM are signed with them, and without them the card
  # shows nothing once Secure Boot is on.
  #
  # Enrolling changes PCR7, so the TPM unlock fails until it is re-enrolled
  # (YubiKey meanwhile); and the Secure Boot toggle in the firmware setup
  # decides whether the keys are enforced.
  boot.loader.systemd-boot.enable = lib.mkForce false;
  # No kernel command line editing at the menu (lanzaboote reads this): the
  # TPM unlocks the disk unattended, so `init=/bin/sh` would be a root shell.
  boot.loader.systemd-boot.editor = false;
  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl";
    autoGenerateKeys.enable = true;
    # Reboot by hand: the enrolling boot wants someone at the desk.
    autoEnrollKeys.enable = true;
  };
  boot.loader.efi.canTouchEfiVariables = true;
  # Menu hidden, as on celebi: hold Space at power-on for older generations.
  # Windows has its own ESP and boots through its firmware entry
  # (./windows-boot, or F11 at the ASRock logo), never from this menu.
  boot.loader.timeout = 0;
  boot.loader.systemd-boot.configurationLimit = 15;
  # systemd in the initrd: parallel early boot, and the piece that unlocks
  # cryptroot with the TPM (crypttab tpm2-device=auto, ./disko.nix).
  boot.initrd.systemd.enable = true;

  # Boot splash in Catppuccin Macchiato, the desktop's flavour. A normal boot
  # shows it briefly (the TPM unlock is silent). When the disk needs the
  # YubiKey or the recovery passphrase, systemd-cryptsetup's prompts ("plug
  # in the security token", PIN, "confirm presence") show in its password
  # box instead of on a bare console. amdgpu is already in the initrd (early
  # KMS, below), so the splash comes up right away.
  boot.plymouth = {
    enable = true;
    theme = "catppuccin-macchiato";
    themePackages = [ (pkgs.catppuccin-plymouth.override { variant = "macchiato"; }) ];
  };
  # Quiet boot: kernel and udev chatter would otherwise draw over the splash
  # (boot.plymouth adds `splash` itself). Errors still reach the console;
  # systemd shows status only when a unit fails or stalls.
  boot.kernelParams = [
    "quiet"
    "udev.log_level=3"
    "systemd.show_status=auto"
  ];
  boot.consoleLogLevel = 3;
  boot.initrd.verbose = false;
  # No ZFS (rowlett had it but nothing used it): it pins the kernel to what
  # ZFS supports. ext4 stays for reading rowlett's old drives.
  boot.supportedFilesystems = [
    "btrfs"
    "ext4"
    "exfat"
    "ntfs"
  ];

  # Swap: zram first (compressed RAM, never touches the disk), the 8 GB
  # swapfile in ./disko.nix only as overflow at lower priority. rowlett's
  # 34 GB disk swap let it thrash long before earlyoom's swap threshold was
  # reached, and paged devbox's memory out to disk.
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };
  # The usual zram tuning: swapping to compressed RAM beats dropping page
  # cache, and swap readahead buys nothing from RAM.
  boot.kernel.sysctl = {
    "vm.swappiness" = 180;
    "vm.page-cluster" = 0;
  };

  # Hourly/daily snapshots of /home (btrfs, ./disko.nix). An undo for
  # mistakes, not a backup: same disk. `snapper -c home list`; old files
  # under /home/.snapshots/<n>/snapshot/.
  services.snapper.configs.home = {
    SUBVOLUME = "/home";
    ALLOW_USERS = [ "chris" ];
    SYNC_ACL = true;
    TIMELINE_CREATE = true;
    TIMELINE_CLEANUP = true;
    TIMELINE_LIMIT_HOURLY = 24;
    TIMELINE_LIMIT_DAILY = 7;
    TIMELINE_LIMIT_WEEKLY = 4;
    TIMELINE_LIMIT_MONTHLY = 3;
    TIMELINE_LIMIT_YEARLY = 0;
  };
  systemd.tmpfiles.rules = [
    # snapper keeps /home's snapshots in this nested subvolume.
    "v /home/.snapshots 0750 root root -"
    # Nested subvolumes are left out of @home's snapshots: game installs,
    # docker layers and caches churn too much to keep hourly copies of.
    # Created on first boot, before anything else writes there.
    "d /home/chris/.local 0755 chris users -"
    "d /home/chris/.local/share 0755 chris users -"
    "v /home/chris/.local/share/Steam 0755 chris users -"
    "v /home/chris/.local/share/docker 0710 chris users -"
    "v /home/chris/.cache 0700 chris users -"
    # devbox's disk images: NOCOW, inherited by files created afterwards.
    "h /var/lib/microvms - - - - +C"
  ];

  # aarch64 binfmt: lets `nix build` cross-compile aarch64-linux derivations
  # transparently (via qemu user-mode emulation). Needed to build SD images
  # for the satellites/ Pis from this x86_64 host.
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  networking.hostName = "meloetta"; # Define your hostname.

  # Miku teal for every themed piece (celebi is mauve; see common/theme).
  fleet.theme.accent = "teal";
  # Bibata at the size rowlett always used (celebi: 20).
  fleet.desktop.cursorSize = 24;
  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Set your time zone.
  time.timeZone = "America/Los_Angeles";

  # Enable the X11 windowing system.
  services.xserver.enable = true;

  # Enable the KDE Plasma Desktop Environment.
  services.displayManager = {
    sddm.enable = true;
    sddm.wayland.enable = true;
    sddm.wayland.compositor = "kwin";
    defaultSession = "plasma";
  };

  services.desktopManager.plasma6.enable = true;

  fonts.packages = [
    (pkgs.google-fonts.override { fonts = [ "Libre Barcode 128" ]; })
  ];

  # Enable RDP. The xrdp session runs XFCE, NOT Plasma. Plasma 6 boots through
  # the per-user systemd manager and owns single-instance D-Bus names
  # (org.kde.KWin, org.kde.plasmashell, org.kde.ksmserver ...), so a second
  # Plasma session for the same user -- which is exactly what xrdp spawns while
  # you are logged into Plasma locally on seat0 -- black-screens: plasmashell
  # never starts on the new display and kwin_x11 restart-loops forever. XFCE
  # has no such conflict, so this yields a separate remote desktop alongside
  # the local Plasma session (same approach as the devbox guest, see
  # common/devbox/guest.nix). SDDM gains an extra "Xfce Session" entry; the
  # default session stays Plasma. Deliberately `xfce4-session`, NOT
  # `startxfce4`: the latter runs xinitrc, which does
  # `dbus-update-activation-environment --systemd --all` and would overwrite
  # DISPLAY / XDG_SESSION_* in the shared user systemd manager with the RDP
  # session's values, breaking the local Plasma session's services.
  services.xserver.desktopManager.xfce.enable = true;
  services.xrdp.enable = true;
  # The session is launched through a wrapper, for two reasons:
  #  1) Force X11 backends. The local Plasma Wayland session's socket
  #     ($XDG_RUNTIME_DIR/wayland-0) is visible to the RDP session, and
  #     libwayland falls back to exactly that name when WAYLAND_DISPLAY is
  #     unset. GTK3/4 and Qt prefer Wayland when a socket is reachable, so
  #     without this every XFCE component attaches to the LOCAL compositor
  #     (panel + desktop pop up on the physical screen, xfwm4 never starts)
  #     and the RDP display stays black.
  #  2) Indirect through /run/current-system so the xrdp.conf derivation --
  #     and therefore xrdp-sesman's unit -- does not change when the wrapper
  #     does. The NixOS module sets X-RestartIfChanged=false on sesman (a
  #     restart drops live RDP sessions), so any change to the *literal*
  #     startwm command silently keeps the OLD one until
  #     `sudo systemctl restart xrdp-sesman`. With the indirection, wrapper
  #     edits apply on the next RDP login.
  services.xrdp.defaultWindowManager = "/run/current-system/sw/bin/xrdp-xfce-session";
  # Over tailscale only: rowlett opened 3389 (password logins) to the LAN.
  services.xrdp.openFirewall = false;
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 3389 ];

  # The xrdp XFCE session (Catppuccin, common/xfce) and Plasma share one
  # dconf. xfsettingsd copies XFCE's GTK theme into
  # org.gnome.desktop.interface, which Plasma's Wayland GTK apps read ahead of
  # the settings.ini kde-gtk-config writes, so they'd pick up whatever XFCE
  # last set (it had already left Adwaita there). Pin and lock it to Breeze,
  # which kde-gtk-config colours from the Plasma scheme; xfsettingsd's write
  # then fails harmlessly, and XFCE's own (X11) apps still get their theme
  # through XSETTINGS.
  programs.dconf.profiles.user.databases = [
    {
      settings."org/gnome/desktop/interface".gtk-theme = "Breeze";
      locks = [ "/org/gnome/desktop/interface/gtk-theme" ];
    }
  ];
  environment.systemPackages = [
    # `sbctl status` / `sudo sbctl verify`: Secure Boot state and signatures.
    pkgs.sbctl
    # Searchable app menu for the xrdp XFCE panel (common/xfce, via home.nix).
    pkgs.xfce4-whiskermenu-plugin
    (pkgs.writeShellScriptBin "xrdp-xfce-session" ''
      unset WAYLAND_DISPLAY
      export GDK_BACKEND=x11
      export QT_QPA_PLATFORM=xcb
      export SDL_VIDEODRIVER=x11
      export CLUTTER_BACKEND=x11
      export MOZ_ENABLE_WAYLAND=0
      export ELECTRON_OZONE_PLATFORM_HINT=x11
      export XDG_SESSION_TYPE=x11
      # Do not let xfce4-session spawn its own ssh-agent: it exports the new
      # SSH_AUTH_SOCK into the shared user systemd manager, replacing the
      # gpg-agent socket the local Plasma session (and everything dbus- or
      # systemd-started) relies on. gpg-agent already serves SSH here.
      ${pkgs.xfconf}/bin/xfconf-query -c xfce4-session \
        -p /startup/ssh-agent/enabled -n -t bool -s false
      exec xfce4-session
    '')
  ];

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  nixpkgs.config.allowUnfree = true;

  nix.settings.trusted-users = [ "root" "@wheel" ];

  # Trust the nixos-raspberrypi binary cache so SD-image builds for the
  # satellites/ Pis don't recompile the kernel / ffmpeg / etc. from source
  # under aarch64 emulation. Without these lines, the flake's nixConfig
  # substituter additions are silently ignored in non-interactive builds.
  # christopherjmiller.cachix.org receives our own SD-image build outputs
  # via the satellites-sd-images GitHub Actions workflow (runs on native
  # aarch64 runners), so subsequent local builds just substitute.
  nix.settings.trusted-substituters = [
    "https://nixos-raspberrypi.cachix.org"
    "https://christopherjmiller.cachix.org"
  ];
  nix.settings.trusted-public-keys = [
    "nixos-raspberrypi.cachix.org-1:4iMO9LXa8BqhU+Rpg6LQKiGa2lsNh/j2oiYLNOQ5sPI="
    "christopherjmiller.cachix.org-1:SpwpBjcK+4KV9+rd6V5+01ivGMu4KPBytdgbst3GNnE="
  ];

  # GPU Support
  services.xserver.videoDrivers = [ "amdgpu" ];
  # Early KMS, as rowlett had (here, not in the regenerated
  # hardware-configuration.nix). Loads for both the RX 6600 and the iGPU.
  boot.initrd.kernelModules = [ "amdgpu" ];

  hardware.graphics.enable = true;
  hardware.graphics.enable32Bit = true;
  hardware.graphics.extraPackages = with pkgs; [
    vulkan-loader
    vulkan-tools
    vulkan-headers
    vulkan-validation-layers
    vulkan-extension-layer
  ];

  # QMK Keyboard Support
  hardware.keyboard.qmk.enable = true;

  # Enable CUPS to print documents.
  services.printing.enable = true;

  # Enable touchpad support (enabled default in most desktopManager).
  # services.xserver.libinput.enable = true;

  services.flatpak.enable = true;

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.chris = {
    isNormalUser = true;
    description = "Chris Miller";
    extraGroups = [
      "scanner"
      "lp"
      "networkmanager"
      "wheel"
      "dialout"
      "input"
      "ydotool"
    ];
    shell = pkgs.zsh;
    linger = true;
    # Same identity celebi and the devbox guest trust: the ed25519 key in
    # chris's gpg-agent. Public half only; sudo still needs the password.
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICHR4q3amhKDhCF6+xa3oTXJX2ycN503+cEo/gpnOkFt git@chrismiller.xyz"
    ];
  };

  programs.gnupg.agent.pinentryPackage = pkgs.pinentry-qt;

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

  # SSH: keys only (chris's key above), celebi's settings. Port 22 stays
  # open on the LAN as well: meloetta lives at home, and it has to be
  # reachable before tailscale is logged in.
  services.openssh = {
    enable = true;
    settings = {
      X11Forwarding = true;
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  services.tailscale.enable = true;
  # Use the vyos router's subnet routes (kvm, mac-studio — common/configuration.nix).
  services.tailscale.extraSetFlags = [ "--accept-routes" ];

  # galaxy's NFS exports (CephFS, served by NFS-Ganesha on the cluster's
  # lan-internal LB IP). Both are mirrored to B2 nightly; see luma-homeops
  # docs/backups.md.
  #   /mnt/family  — family archive: Immich indexes it (06:00 UTC), shared
  #                  with the family as albums. B2: galaxy-family (03:30 UTC).
  #   /mnt/archive — Chris's personal cold files, never in Immich.
  #                  B2: galaxy-archive (04:00 UTC).
  # The exports only admit 192.168.0.21/32 — LAN only. Away from home, read
  # the B2 mirrors instead (common/galaxy-b2-mounts.nix on celebi).
  # .21 was rowlett's address: meloetta needs that DHCP reservation (or its
  # own address added to the exports) before these mounts work.
  #  - automount + noauto: nothing blocks boot or login when the cluster is
  #    down; the mount happens on first access and drops after 10 idle min.
  #  - hard (the default) on purpose: a soft mount can silently truncate a
  #    write on timeout, which is the wrong trade for an archive.
  #  - Ceph sits on SMR disks: throttle bulk copies (rsync --bwlimit=8M);
  #    sustained writes past ~25 GiB stall the whole cluster.
  # Everything on both volumes is 1000:1000 and the exports are
  # no_root_squash, so chris (uid 1000) writes with matching ownership.
  fileSystems =
    let
      galaxyNfs = path: {
        device = "192.168.0.230:${path}";
        fsType = "nfs4";
        options = [
          # 4.1, not the negotiated 4.2: with 4.2 the kernel reads via
          # READ_PLUS (CONFIG_NFS_V4_2_READ_PLUS=y), and every read from
          # galaxy's NFS-Ganesha came back EIO while metadata and writes
          # worked (2026-10-13; mountstats showed 217 READ_PLUS, 0 READ).
          "nfsvers=4.1"
          "x-systemd.automount"
          "noauto"
          "x-systemd.idle-timeout=600"
          "x-systemd.mount-timeout=30s"
          "_netdev"
        ];
      };
    in
    {
      "/mnt/family" = galaxyNfs "/family";
      "/mnt/archive" = galaxyNfs "/archive";
    };

  # Give the devbox guest time to shut down cleanly. microvm.nix's template
  # sets TimeoutSec=150 (start AND stop); the guest's own shutdown can take
  # longer than that when an RDP session is up (seen 2026-09-14: stop requested
  # 11:04:20, SIGKILLed by the host at 11:06:53 mid-shutdown). Every such kill
  # is an unclean unmount of home-dev.img and nix-overlay.img, which is the
  # "corrupt nix DB / half-written state" failure `devvm-reset-overlay` exists
  # for. The 2026-09-21 trace pinned the stall on the dev user's `systemd
  # --user` instance eating user@.service's full 120 s stop timeout (now
  # capped at 30 s in common/devbox/guest.nix), followed by the host paging
  # the guest's swapped-out RAM back in for the final reboot (now bounded by
  # the guest's memory settings there). This stays as the safety net. Only
  # the stop side is raised; startup keeps microvm's default.
  #
  # OOMScoreAdjust: the VM is the largest process on the box by far, so both
  # the kernel OOM killer and earlyoom (below) would pick qemu first — and a
  # SIGTERM/SIGKILL to qemu is exactly the unclean-unmount corruption above.
  # 2026-09-21 came within 2 % of earlyoom's swap threshold. -900 makes its
  # oom_score read 0 unless it alone exceeds ~90 % of RAM: everything on the
  # desktop is cheaper to lose than the guest's filesystems. virtiofsd gets
  # the same: losing the ro-store share hangs the guest, same outcome.
  systemd.services."microvm@devbox" = {
    overrideStrategy = "asDropin";
    serviceConfig.TimeoutStopSec = "10min";
    serviceConfig.OOMScoreAdjust = -900;
  };
  systemd.services."microvm-virtiofsd@devbox" = {
    overrideStrategy = "asDropin";
    serviceConfig.OOMScoreAdjust = -900;
  };

  # Never sleep: a suspended meloetta freezes the devbox guest and drops
  # whoever is on it over tailscale (ssh, xrdp). Plasma's default power
  # profile suspended it after ~15 idle minutes, even on AC (2026-12-14: six
  # times in one day). With sleep disallowed here, logind reports it as
  # unsupported, so PowerDevil's idle timer and the Sleep menu entries leave
  # it alone too. What it does instead when idle (lock, monitors off, dim
  # case LEDs) is ./idle.nix.
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowHybridSleep = "no";
    AllowSuspendThenHibernate = "no";
  };

  # OpenRGB's device rules, for ./idle.nix's case lights: the LED
  # controller's hidraw node is the logged-in user's on purpose, not only
  # by way of the VIA keyboard rule that happens to open every hidraw node.
  services.udev.packages = [ pkgs.openrgb ];

  # This store is the devbox guest's read-only lower /nix/store, over
  # virtiofs. A file whose inode is swapped out from under the guest gives
  # it ESTALE on that path until it drops the cached entry. The nightly
  # `nix-store --optimise` (common/configuration.nix) does exactly that: it
  # replaces each duplicate file with a hard link to the existing
  # /nix/store/.links copy. On 2026-11-14 the 00:05 run relinked the
  # previous day's paths, including the booted guest system, and the guest
  # couldn't exec bash or sshd-session by morning (details in
  # common/devbox/guest.nix by the store share). With auto-optimise-store,
  # nix dedupes a path while adding it, before the guest can see it, so no
  # later pass has anything left to relink. Paths added before this switch
  # stay un-deduplicated. To reclaim that space, run `sudo nix-store
  # --optimise` once while the devbox is down.
  nix.settings.auto-optimise-store = true;
  nix.optimise.automatic = lib.mkForce false;

  # devbox dev VM controls (off-by-default microVM; see common/devbox/).
  # `devvm-up` wakes it, its tailscale lights up, then RDP/SSH over the tailnet.
  # `devvm-console` is break-glass: it stops the service and runs the qemu
  # runner in the foreground so you get the autologin serial console (Ctrl-a x
  # to quit) — used for first-boot `tailscale up` / `gh auth login`.
  programs.zsh.shellAliases = {
    devvm-up = "sudo systemctl start microvm@devbox";
    devvm-down = "sudo systemctl stop microvm@devbox";
    devvm-status = "systemctl status microvm@devbox";
    devvm-log = "journalctl -u microvm@devbox -f";
    # Is meloetta swapping the guest? MemorySwapCurrent should stay near 0; if
    # it climbs into the GiBs the guest is about to become unreachable (sshd
    # dropping at kex) — see the Memory notes in common/devbox/guest.nix.
    devvm-mem = "echo '== devbox (host cgroup) ==' && systemctl show microvm@devbox -p MemoryCurrent -p MemoryPeak -p MemorySwapCurrent -p MemorySwapPeak | numfmt --delimiter== --field=2 --to=iec --invalid=ignore && echo '== meloetta ==' && free -h";
    # Restart the RUNNING VM into the staged config. Normally unnecessary:
    # `nixos-rebuild switch` on meloetta already restarts a running devbox
    # when its closure changed (microvm.nix restartIfChanged, default for
    # declarative VMs), and `devvm-up` starts a stopped one on the new config.
    # Don't run it right after such a switch: its stop sends the ACPI power
    # button, which a guest still booting drops, and the stop then waits out
    # TimeoutStopSec (10 min). Unstick with `ssh dev@devbox sudo poweroff`.
    devvm-update = "sudo systemctl restart microvm@devbox && echo 'devbox restarted into current config; devvm-log to watch it boot'";
    # Foreground console for first-boot/break-glass. Two gotchas baked in:
    #  1) virtiofsd is PartOf microvm@devbox, so stopping the service kills the
    #     store-share daemon — start it back up before the foreground run.
    #  2) the runner does a relative `touch home-dev.img`, so cwd must be the
    #     state dir. Quit qemu with Ctrl-a x, then `devvm-up`.
    devvm-console = "sudo systemctl stop microvm@devbox && sudo systemctl start microvm-virtiofsd@devbox && ( cd /var/lib/microvms/devbox && sudo -u microvm ./current/bin/microvm-run )";
    # Recovery for a corrupt writable store overlay. Symptom: the VM restart-
    # loops into emergency mode, `devvm-log` showing "[FAILED] Failed to start
    # Find NixOS closure" every boot (an unclean guest shutdown corrupts the
    # Nix store DB in nix-overlay.img; the boot closure itself is fine on the
    # host, so a host rebuild does NOT fix it). This wipes that overlay — it
    # holds only guest-built, rebuildable store paths and is never needed to
    # boot — and lets microvm recreate it fresh on start. /home/dev (repos,
    # docker, sccache/cargo caches) and tailscale-state are on separate volumes
    # and are untouched. The dev user's shell config is store-managed, so
    # home-manager activation on the fresh boot restores it automatically. If
    # the VM boots fine and only the shell is broken, DON'T wipe the overlay —
    # run `dev-fix-shell` inside the VM instead.
    devvm-reset-overlay = "echo 'Wipes nix-overlay.img (guest nix build cache; rebuildable). /home/dev + tailscale state untouched.' && read -q 'REPLY?Proceed? [y/N] ' && echo && sudo systemctl stop microvm@devbox && sudo rm -f /var/lib/microvms/devbox/nix-overlay.img && sudo systemctl start microvm@devbox && echo 'overlay recreated; devvm-log to watch it boot'";
  };

  # OOM safety net for development workloads
  services.earlyoom = {
    enable = true;
    freeMemThreshold = 5;
    freeSwapThreshold = 10;
    enableNotifications = true;
  };

  # Cap Firefox's cgroup. 2026-10-18: a ChatGPT tab ran away to 25.5G RAM +
  # 16.9G swap in 5 min (session restore re-triggered it right after a kill),
  # freezing the whole desktop. earlyoom above never fired — it needs <10 %
  # swap free, i.e. ~31G of this 34G swap filled, and the box is unusable
  # long before that. With a cgroup cap the kernel OOM-kills the biggest
  # process inside Firefox's cgroup (the runaway content process → "tab
  # crashed") and nothing outside it notices. OOMPolicy=continue keeps
  # systemd from stopping the rest of Firefox when that happens (default is
  # stop = whole browser closes). Normal peaks this week: ≤6.2G RAM, ≤0.9G
  # swap. KDE launches Firefox as a transient app-firefox@<uuid>.service;
  # template drop-ins apply to those. Raw unit text, not
  # systemd.user.services, because the latter injects Type=simple over KDE's
  # own unit type. KDE launches and vicinae ones (via app-unit, see
  # ./plasma.nix) are covered — `firefox` started from a
  # terminal lands in the terminal's scope.
  systemd.user.units."app-firefox@.service" = {
    overrideStrategy = "asDropin";
    text = ''
      [Service]
      MemoryMax=12G
      MemorySwapMax=2G
      OOMPolicy=continue
    '';
  };

  security.pam.services.kwallet = {
    name = "kwallet";
    enableKwallet = true;
  };

  # Docker: rootless only. rowlett also ran the root daemon, and its `docker`
  # group is root without a password. setSocketVariable points DOCKER_HOST
  # at the rootless daemon; its data is the nested subvolume
  # ~/.local/share/docker (tmpfiles above).
  virtualisation.docker.rootless = {
    enable = true;
    setSocketVariable = true;
    daemon.settings.features.buildkit = true;
  };
  # Weekly prune, as rowlett's autoPrune did for the root daemon (that
  # option doesn't cover rootless).
  systemd.user.services.docker-prune = {
    description = "Prune unused rootless Docker data";
    environment.DOCKER_HOST = "unix://%t/docker.sock";
    serviceConfig.Type = "oneshot";
    script = "${config.virtualisation.docker.rootless.package}/bin/docker system prune --force";
  };
  systemd.user.timers.docker-prune = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "weekly";
      Persistent = true;
    };
  };

  # Steam at the system level (rowlett had it as a plain user package):
  # controller udev rules, 32-bit graphics, Remote Play ports, and a
  # gamescope session at the login screen.
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    gamescopeSession.enable = true;
    extraCompatPackages = [ pkgs.proton-ge-bin ];
  };
  programs.gamemode.enable = true;

  # Collect garbage mid-build when space gets tight, on top of the weekly gc
  # (common/configuration.nix); rowlett's disk ran nearly full.
  nix.settings.min-free = 50 * 1024 * 1024 * 1024;
  nix.settings.max-free = 150 * 1024 * 1024 * 1024;

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;
  # (mosh — resilient remote shells — is enabled fleet-wide in
  # ../../common/configuration.nix, which opens its UDP range.)

  # VPN-friendly networking defaults.
  # Without these, any non-trivial WireGuard tunnel (wg-quick configs,
  # Mullvad, ad-hoc dev VPNs) will handshake successfully but silently drop
  # return traffic because strict rpfilter rejects decrypted packets whose
  # src IP doesn't match the kernel FIB's expected interface.
  networking.firewall.checkReversePath = "loose";

  # systemd-resolved so per-interface DNS (resolvectl dns <iface> <ip>) works
  # cleanly. Without it, wg-quick's `DNS = ...` line is silently a no-op on
  # NixOS (nixpkgs#139526).
  services.resolved = {
    enable = true;
    # Last-resort resolvers so the box keeps DNS when every tunnel is down
    # or a tunnel pushed a private resolver that is unreachable.
    settings.Resolve.FallbackDNS = [ "1.1.1.1" "9.9.9.9" ];
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "26.05"; # Did you read the comment?

}
