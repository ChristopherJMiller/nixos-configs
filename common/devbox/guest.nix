# common/devbox/guest.nix
#
# The `devbox` dev VM: a headless XFCE desktop reached over RDP via the
# personal tailnet (see ./tailnets.nix). Runs as an OFF-BY-DEFAULT qemu microVM on
# rowlett (see flake.nix: `microvm.vms.devbox`, autostart = false).
#
# Access model:
#   * In — the PERSONAL tailnet makes it `devbox`: RDP (xfreerdp / Remmina /
#     KRDC) or `ssh dev@devbox` from anywhere on it. That daemon runs in
#     userspace mode (no TUN) purely as the inbound door.
#   * Out — straight out qemu's user-mode (slirp) NIC; no other tailnet.
#   * Bootstrap / break-glass — qemu user-mode networking forwards, on
#     rowlett's LOOPBACK only, 127.0.0.1:2222 -> :22 and :13389 -> :3389 (host
#     13389, since rowlett's own xrdp holds 3389); plus serial-console
#     autologin (ttyS0). Nothing is exposed on the LAN.
#
# Git is HTTPS-via-`gh` (never SSH) and GPG-signs every commit with Chris's
# key (see /etc/gitconfig below). Chris's (passphrase-protected) SSH and GPG
# keys are copied by hand into /home/dev/.ssh and /home/dev/.gnupg; private
# keys never go through Nix. Pushes never wait on an agent or pinentry; a
# commit does while the signing key is locked (`gpg-unlock` unlocks it).
# Persistent state lives on volumes; the rootfs is otherwise ephemeral.
{
  config,
  pkgs,
  lib,
  ...
}:

let
  forgejo = import ../forgejo.nix;

  # Chris's GPG key (rsa3072/6BFB8037115ADE26, uid git@chrismiller.xyz) —
  # the one copied into /home/dev/.gnupg. Signs every devbox commit.
  signingKey = "E9245FED84E0EC721C7B5C336BFB8037115ADE26";
  gpg = "${config.programs.gnupg.package}/bin/gpg";

  # ---- Store GC guard (why: see "Store GC" below) ----------------------------
  realNix = config.nix.package;
  lowerStore = "/nix/.ro-store";
  upperStore = "${config.microvm.writableStoreOverlay}/store";

  # Written for whoever hits it, agents included: they read it and stop.
  gcRefuse = pkgs.writeShellScript "devbox-gc-refuse" ''
    cat >&2 <<EOF
    devbox: '$1' is disabled in this VM, because it can take the VM down.

    /nix/store here is an overlay on top of the host's whole store. Nix's
    garbage collector deletes every path this VM's own database doesn't
    root, host paths included, and each of those deletes leaves an overlay
    whiteout that hides the path from the VM. On 2026-12-18 one GC run hid
    the running system, and nothing new could start until the VM was killed.

    To free space, run 'devbox-gc' (--dry-run to preview). It deletes only
    dead paths that were built or fetched inside this VM. If the overlay is
    still full, ask Chris to run 'devvm-reset-overlay' on the host.
    Read-only queries still work: nix-store --gc --print-dead/--print-roots,
    nix store gc --dry-run. Don't work around this check.
    EOF
    exit 1
  '';

  # hiPrio in systemPackages, so these shadow nix's own bin/ entries. Anything
  # that isn't a store-deleting command execs the real binary unchanged.
  nixGcGuard = pkgs.symlinkJoin {
    name = "nix-gc-guard";
    paths = [
      (pkgs.writeShellScriptBin "nix-collect-garbage" ''
        for a in "$@"; do
          if [ "$a" = --dry-run ]; then exec ${realNix}/bin/nix-collect-garbage "$@"; fi
        done
        exec ${gcRefuse} nix-collect-garbage
      '')
      (pkgs.writeShellScriptBin "nix-store" ''
        op="" query=""
        for a in "$@"; do
          case $a in
            --gc | --delete | --optimise) op=$a ;;
            --print-dead | --print-live | --print-roots) query=1 ;;
          esac
        done
        if [ -n "$op" ] && [ -z "$query" ]; then exec ${gcRefuse} "nix-store $op"; fi
        exec ${realNix}/bin/nix-store "$@"
      '')
      (pkgs.writeShellScriptBin "nix" ''
        prev="" op="" dry=""
        for a in "$@"; do
          if [ "$a" = --dry-run ]; then dry=1; fi
          if [ "$prev" = store ]; then
            case $a in gc | delete | optimise) op="nix store $a" ;; esac
          fi
          prev=$a
        done
        if [ -n "$op" ] && [ -z "$dry" ]; then exec ${gcRefuse} "$op"; fi
        exec ${realNix}/bin/nix "$@"
      '')
    ];
  };

  # The one store GC that is safe here: deletes dead paths that exist ONLY in
  # the overlay's upper layer (built or fetched inside the VM). A dead path
  # that is also in the host's store is skipped, since deleting it frees
  # nothing and just writes a whiteout that hides it.
  devboxGc = pkgs.writeShellApplication {
    name = "devbox-gc";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.gnused
    ];
    text = ''
      dry=""
      case "''${1:-}" in
        "") ;;
        -n | --dry-run) dry=1 ;;
        *)
          echo "usage: devbox-gc [--dry-run]" >&2
          exit 2
          ;;
      esac
      upper=${upperStore}
      lower=${lowerStore}
      list=$(mktemp)
      trap 'rm -f "$list" "$list.next" "$list.keep"' EXIT

      echo "devbox-gc: listing dead paths (walks the whole merged store, takes a few minutes)" >&2
      ${realNix}/bin/nix-store --gc --print-dead |
        while IFS= read -r p; do
          name=''${p#/nix/store/}
          [ -c "$upper/$name" ] && continue # whiteout: already hidden
          { [ -e "$upper/$name" ] || [ -L "$upper/$name" ]; } || continue # host-only
          { [ -e "$lower/$name" ] || [ -L "$lower/$name" ]; } && continue # on the host too
          echo "$p"
        done >"$list"
      count=$(wc -l <"$list")

      if [ -n "$dry" ]; then
        cat "$list"
        echo "devbox-gc: $count paths would be deleted" >&2
        exit 0
      fi
      if [ "$count" -eq 0 ]; then
        echo "devbox-gc: nothing to delete" >&2
        exit 0
      fi
      echo "devbox-gc: deleting $count paths built inside the VM" >&2
      df -h ${config.microvm.writableStoreOverlay} | tail -n 1
      # One call with the whole list, never batches. Given explicit paths, Nix
      # refuses any path with a referrer outside the call (or, under
      # keep-derivations, a .drv whose output is outside it), and the first
      # refusal aborts the call. The dead set is closed under referrers, so a
      # single call goes through; 200-path batches failed every time
      # (2026-12-21: 97 of 97 batches, nothing freed). A path that came alive
      # since the scan is dropped with its closure, and the rest goes again.
      while [ -s "$list" ]; do
        if out=$(${realNix}/bin/nix --extra-experimental-features nix-command store delete --stdin <"$list" 2>&1); then
          printf '%s\n' "$out" | tail -n 1 >&2
          break
        fi
        alive=$(printf '%s\n' "$out" | sed -n "s/.*Cannot delete path '\([^']*\)' since it is still alive.*/\1/p" | head -n 1)
        if [ -z "$alive" ]; then
          printf '%s\n' "$out" >&2
          echo "devbox-gc: the delete failed; run it again" >&2
          break
        fi
        echo "devbox-gc: keeping $alive (alive since the scan) and its closure" >&2
        ${realNix}/bin/nix-store --query --requisites "$alive" >"$list.keep"
        grep -vxF -f "$list.keep" "$list" |
          while IFS= read -r p; do
            if [ -e "$p" ] || [ -L "$p" ]; then echo "$p"; fi
          done >"$list.next" || true
        mv "$list.next" "$list"
      done
      df -h ${config.microvm.writableStoreOverlay} | tail -n 1
    '';
  };
in
{
  imports = [
    ./tailnets.nix
    ../theme
  ];

  # Green, so a devbox session never passes for celebi (mauve) or rowlett
  # (teal) inside a fullscreen remote window.
  fleet.theme.accent = "green";

  networking.hostName = "devbox";
  system.stateVersion = "25.11";

  # ---- microVM shape -------------------------------------------------------
  microvm.hypervisor = "qemu";
  microvm.vcpu = 12; # of rowlett's 16 threads

  # ---- Memory ---------------------------------------------------------------
  # rowlett has 31 GiB and its own desktop wants ~13 of them. The guest's RAM
  # is a host memfd that the host can only reclaim by SWAPPING it out, and the
  # guest fills whatever it is given with page cache within a day. At 26 GiB
  # that ended (2026-09-21) with 15 GiB of guest memory in rowlett's swap, a
  # guest thrashing so hard that sshd dropped connections at key exchange
  # ("can't reach devbox" — tailscale and the loopback forward were both fine),
  # and a `devvm-down` that crawled while the host paged it all back in at
  # ~80 MB/s. Three levers, all needed:
  #  1) mem: a ceiling rowlett can actually back. 16 GiB touched-set worst
  #     case leaves the host ~15 GiB — headroom over what it uses.
  #  2) balloon: virtio-balloon with free-page-reporting. The guest hands
  #     freed pages (a finished build, evicted cache) back to the host instead
  #     of them staying resident-or-swapped until the VM stops. Nothing ever
  #     inflates it from the host (no initialBalloonMem, no `microvm-balloon`
  #     calls) — only the reporting side is in play. qemu 10.x no longer
  #     inhibits balloon discards for vhost-user devices, so the virtiofs
  #     ro-store share below doesn't defeat it.
  #  3) direct on the data volumes (below): qemu opens them O_DIRECT so the
  #     host doesn't ALSO page-cache home-dev.img / nix-overlay.img. That
  #     second copy of the guest's disk data was ~17 GiB of the host's RAM
  #     while the guest's own copy of the same data sat in swap.
  # `devvm-mem` on rowlett shows the guest's resident/swapped footprint.
  microvm.mem = 16384; # 16 GiB
  microvm.balloon = true; # -device virtio-balloon-pci,free-page-reporting=on

  # ---- GPU: Venus (Vulkan forwarded to rowlett's RX 6600) --------------------
  # Not passthrough: the RX 6600 is rowlett's only GPU and drives its desktop.
  # Instead a virtio-gpu device serialises the guest's Vulkan calls (mesa's
  # `virtio` driver) to virglrenderer in the qemu process, which replays them
  # on the host's RADV. `headless` = `-display egl-headless`: qemu gets a GL
  # context on rowlett's render node, opens no window, and so still runs as a
  # systemd job. `hostmem` is the size of the BAR window that GPU memory is
  # mapped through — address space, not RAM taken from the guest or host.
  # Requirements (all met as of 2026-11): host kernel >= 6.13 (KVM PFNMAP fix
  # RADV needs), qemu >= 9.2 with --enable-virglrenderer, virglrenderer
  # >= 1.0 with -Dvenus=true. The faster DRM native context (the guest runs
  # real RADV/radeonsi) needs a newer qemu than 10.2.
  # Only Vulkan clients (Zed, vkcube…) use it; GL clients (Firefox, Chromium)
  # stay on llvmpipe, since xrdp's X server has no DRI3 for virgl GL either.
  # Trade-offs: the VM shares rowlett's 8 GB of VRAM, a GPU hang it triggers
  # can reset amdgpu under rowlett's desktop, and the guest gets a path into
  # the host GPU stack. Drop this block to go back to pure software rendering.
  # Verified 2026-11-13 (scratch copy of this VM): `vulkaninfo` lists
  # "Virtio-GPU Venus (AMD Radeon RX 6600 XT (RADV NAVI23))", and Zed paging
  # through a file used 0.4 cores instead of ~5 on llvmpipe (whole VM: 1.3
  # vs 5.4 cores of rowlett's CPU).
  microvm.graphics = {
    enable = true;
    backend = "headless";
    vulkan = "venus";
    hostmem = "4G";
  };
  # qemu_kvm with virglrenderer rebuilt to link libvulkan: the 26.05 build
  # dlopens a bare "libvulkan.so" that nothing on the host's library path
  # provides, so every Venus context failed ("vkr: failed to open libvulkan")
  # and the guest's vkCreateInstance returned ERROR_OUT_OF_HOST_MEMORY.
  # nixpkgs-unstable already sets -Dvulkan-dload=false; drop this override
  # once 26.05 has it. Not unstable's qemu 11.1: its new display cleanup
  # segfaults inside radeonsi at every exit with egl-headless (even with a
  # plain virtio-gpu-pci), so each VM stop would end in a core dump.
  microvm.qemu.package = pkgs.qemu_kvm.override {
    virglrenderer = pkgs.virglrenderer.overrideAttrs (old: {
      mesonFlags = old.mesonFlags ++ [ (lib.mesonBool "vulkan-dload" false) ];
    });
  };
  # xrdp's Xorg (xorgxrdp) has no DRI3, and without it mesa's X11 WSI refuses
  # to present from a hardware driver ("No DRI3 support detected"). `sw`
  # renders on the GPU as usual, then hands each finished frame to X through a
  # CPU image (MIT-SHM), the way lavapipe does. That readback plus the RDP
  # encode stay on the CPU; the actual rendering moves to the GPU.
  environment.sessionVariables.MESA_VK_WSI_DEBUG = "sw";

  # ---- Swap ------------------------------------------------------------------
  # Two tiers, so a memory spike in the guest pages out INSIDE the guest
  # rather than OOM-killing a build (and rather than rowlett swapping the
  # guest's memfd, which is what made the VM unreachable on 2026-09-21):
  #  1) zram (priority 100): compressed swap in guest RAM. Its pages count
  #     against the 16 GiB above, so it stretches that ceiling rather than
  #     adding to it.
  #  2) the swap.img volume (priority 10, see Volumes): 8 GiB of disk-backed
  #     overflow. randomEncryption re-runs mkswap under a throwaway key every
  #     boot, so the ext4 that microvm's autoCreate puts on the image doesn't
  #     matter, and discard TRIMs freed swap back out of the sparse image, so
  #     it only takes rowlett disk while in use.
  zramSwap = {
    enable = true;
    priority = 100;
    memoryPercent = 50; # up to 8 GiB of uncompressed pages
  };
  swapDevices = [
    {
      device = "/dev/disk/by-id/virtio-swap";
      priority = 10;
      discardPolicy = "both";
      randomEncryption = {
        enable = true;
        allowDiscards = true;
      };
    }
  ];

  # ---- OOM -------------------------------------------------------------------
  # The kernel OOM killer does not save this VM. 2026-11-21: three agents ran
  # `cargo test`/`cargo check --all-targets` in parallel worktrees (10 rustc,
  # 5 clippy-driver, 24 ld.mold ≈ 14 GiB), which filled RAM and both swap
  # tiers. The kernel could still reclaim file pages (rustc/mold binaries,
  # libs, sources), and each was faulted straight back in. That counts as
  # reclaim progress, so no OOM was declared. The guest then sat at load 112,
  # IO PSI full 88%, reading vda at ~550 MB/s, 13.7 TB over two days. That
  # saturated rowlett's SATA SSD, so the host crawled too. Off-the-shelf
  # triggers would have missed it: MemAvailable read 23% (it counts the
  # thrashing cache), memory PSI was only ~9% (the stall showed as IO), and
  # systemd-oomd kills whole cgroups, which here was the one kitty scope
  # holding every agent. Swap exhaustion is the reliable signal, so earlyoom
  # acts once swap is ≥90% used. The memory bounds are deliberately loose.
  # earlyoom 1.9 measures MemAvailable against MemAvailable+AnonPages, and
  # during this thrash MemAvailable was already 23% of all RAM, so that ratio
  # read higher still. SIGKILL, unlike SIGTERM, interrupts a task blocked on a
  # page-fault read. earlyoom kills one process at a time, compilers and
  # linkers first, so a build fails and the agent that ran it survives.
  services.earlyoom = {
    enable = true;
    freeSwapThreshold = 10; # SIGTERM at ≤10% swap free…
    freeMemThreshold = 60; # …and ≤60% avail
    freeSwapKillThreshold = 5; # SIGKILL at ≤5% swap free…
    freeMemKillThreshold = 50; # …and ≤50% avail
    enableNotifications = true;
    extraArgs = [
      # [.] not \. — systemd's $EARLYOOM_ARGS splitting eats the backslash.
      "--prefer"
      "^(rustc|clippy-driver|ld[.]mold|mold|ld|ld[.]lld|lld|cc1|cc1plus)$"
      "--avoid"
      "^(sshd|sshd-session|xrdp|xrdp-sesman|Xorg|tailscaled|systemd|systemd-.*|dbus-.*|kitty|[.]claude-wrapped)$"
    ];
  };

  # Outbound-only user-mode networking: no LAN presence. In-guest tailscale
  # reaches the tailnet via slirp NAT (+ DERP); nothing is exposed on the LAN.
  microvm.interfaces = [
    {
      type = "user";
      id = "usernet";
      mac = "02:00:00:00:d3:01";
    }
  ];
  # Convenience host->guest forwards on rowlett's loopback only (pre-tailscale
  # bootstrap + fallback). qemu + single user interface (asserted). NOTE: the
  # RDP forward uses host port 13389, NOT 3389 — rowlett runs its OWN xrdp on
  # 3389, so binding 3389 here collides and qemu refuses to start. Reach the
  # guest's RDP locally via `xfreerdp /port:13389 /v:127.0.0.1`; the primary
  # path is still RDP to `devbox` over the tailnet (unaffected).
  microvm.forwardPorts = [
    {
      host = {
        address = "127.0.0.1";
        port = 2222;
      };
      guest.port = 22;
    }
    {
      host = {
        address = "127.0.0.1";
        port = 13389;
      };
      guest.port = 3389;
    }
  ];

  # Read-only host store share (virtiofs) + writable overlay so in-guest
  # `nix build` / `nix develop` works and persists across reboots.
  microvm.shares = [
    {
      source = "/nix/store";
      mountPoint = "/nix/.ro-store";
      tag = "ro-store";
      proto = "virtiofs";
    }
  ];
  microvm.writableStoreOverlay = "/nix/.rw-store";
  # virtiofsd's inode mode stays at microvm.nix's default "prefer": it
  # references each guest-known inode by file handle, so no fd is held per
  # inode. Do NOT set microvm.virtiofsd.inodeFileHandles = "never":
  #  - It costs one O_PATH fd per inode the guest has cached, and the guest
  #    only forgets inodes under memory pressure, which 16 GiB rarely
  #    creates. 2026-11-14: a few hours of agents walking the store cached
  #    about 1M inodes. virtiofsd hit its 1M fd budget ("No more file
  #    descriptors available to the guest") and returned ENFILE for every new
  #    open from then on. In the guest that showed up as "error while loading
  #    shared libraries: libc.so.6 … Error 23" for most concurrent launches,
  #    and sshd failed before its banner. Each of those inodes also pinned
  #    about 1.5 KiB of rowlett's kernel memory.
  #  - It doesn't prevent the ESTALE it was meant to fix. After
  #    1 s (cache=auto), the guest re-looks up a cached name. If the host has
  #    swapped the file's inode, the lookup gets a new node id, and overlayfs
  #    turns that failed lower revalidation into a sticky ESTALE for that
  #    path, whatever virtiofsd holds. Reproduced 2026-11-14 with an fd-holding
  #    FUSE server (libfuse passthrough_ll) under overlayfs.
  # The actual fix is that rowlett never swaps a store inode out from under the
  # guest. It dedupes at add time instead of with the nightly nix-optimise
  # pass, which relinked the previous day's paths at 00:05 on 2026-11-14 and
  # left the guest with `env: 'bash': Stale file handle`. See the devbox
  # section of hosts/rowlett/configuration.nix.

  # Persistent, sparse disks (backing images under /var/lib/microvms/devbox/).
  # Sizes are MiB (max apparent size; images are sparse, so real host usage
  # tracks only what's written — AND what was written-then-freed until the
  # guest TRIMs; see services.fstrim below). WARNING: these sum to ~230 GiB
  # and rowlett's disk runs nearly full — if the guest fills home-dev AND the
  # store overlay it CAN exhaust the host, not just hit ENOSPC in the guest.
  # Nothing garbage-collects the store overlay (see the no-GC note below);
  # `devvm-reset-overlay` empties it. Check `df -h /` on the host before
  # growing any of these.
  # `direct` = O_DIRECT (cache=none): the guest already page-caches its own
  # disks, so a host-side copy is pure double-caching (see Memory above).
  # Guest flushes are still honoured; this is the standard VM-disk mode.
  microvm.volumes = [
    {
      image = "home-dev.img";
      mountPoint = "/home/dev";
      size = 184320;
      direct = true;
    } # 180 GiB — repos, caches, docker data
    {
      image = "nix-overlay.img";
      mountPoint = config.microvm.writableStoreOverlay;
      size = 49152;
      direct = true;
    } # 48 GiB
    {
      image = "tailscale-state.img";
      mountPoint = "/var/lib/tailscale";
      size = 1024;
    } # 1 GiB — personal tailnet node key/prefs
    {
      image = "swap.img";
      mountPoint = null;
      serial = "swap"; # -> /dev/disk/by-id/virtio-swap (see Swap above)
      size = 8192;
      direct = true;
    } # 8 GiB — overflow swap; autoCreate formats it ext4, mkswap'd each boot
  ];

  # Hand freed blocks back to rowlett. qemu runs these volumes with
  # discard=unmap, but nothing in the guest ever issued a TRIM, so every block
  # the guest freed (docker prune, nix GC, cargo clean…) stayed allocated in
  # the sparse image on the host. Found 2026-09-20: /home/dev held 44 GiB
  # inside the guest while home-dev.img occupied 157 GiB on rowlett (+40 GiB
  # of the same in nix-overlay.img) — that's the "rowlett disk mysteriously
  # near-full" pressure. Monotonic timer (boot + every 6h) instead of the
  # module's weekly OnCalendar: the rootfs is tmpfs so Persistent= has no
  # stamp to catch up from, and a wall-clock slot would rarely coincide with
  # this off-by-default VM being up. `sudo fstrim -av` runs it by hand.
  services.fstrim.enable = true;
  systemd.timers.fstrim.timerConfig = {
    OnBootSec = "5min";
    OnUnitActiveSec = "6h";
    AccuracySec = "1min"; # upstream timer: 1h
    RandomizedDelaySec = "1min"; # upstream timer: 100min
  };

  # writableStoreOverlay is incompatible with store optimisation (asserted).
  nix.optimise.automatic = false;
  nix.settings.auto-optimise-store = false;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  nix.settings.trusted-users = [
    "root"
    "dev"
  ];

  # ---- Store GC: blocked, with a safe replacement ---------------------------
  # Nix's own GC must never run in the guest: no nix.gc timer, no
  # min-free/max-free, no `nix-collect-garbage` by hand. /nix/store is an
  # overlay whose LOWER layer is the host's entire store (virtiofs), and the
  # guest's plain local store can't tell the layers apart: GC walks every
  # directory it can see and deletes whatever the guest DB doesn't root, and
  # "deleting" a host path writes an overlay whiteout into nix-overlay.img
  # that hides it from the guest. Runs "freed" 10–110 GiB that were really
  # host paths (whiteouts, not freed space), including paths a LATER guest
  # closure needs. And twice the guest DB didn't have the booted system as a
  # valid root ("skipping invalid root from /run/current-system"), so GC hid
  # the running system itself:
  #  - 2026-09-30, 11:00: the 6-hourly GC (since removed) whited out 1358 of
  #    the booted closure's 1379 paths, systemd included. That is the "Failed
  #    to execute shutdown binary / Freezing execution" 10-min shutdown hang
  #    first seen 2026-09-14/22.
  #  - 2026-12-18, ~14:20: an agent ran `nix-store --gc` ("collect unrooted
  #    paths") and hid 1693 of the booted closure's 1697 paths, glibc
  #    included. Running processes carried on, but nothing new could exec:
  #    sshd closed every connection before its banner, xrdp gave a white
  #    screen, DNS lookups failed, and the VM ignored the ACPI power-off.
  #    The next boot stopped in the initrd at "Failed to start Find NixOS
  #    closure", with 53141 whiteouts in the overlay from agent-run GCs since
  #    12-14.
  # A comment wasn't enough, so three layers:
  #  1) nixGcGuard (let block, hiPrio in systemPackages): nix-collect-garbage,
  #     `nix-store --gc/--delete/--optimise` and `nix store gc/delete/optimise`
  #     refuse with an explanation pointing at devbox-gc. Read-only queries
  #     (--print-dead, --print-roots, --dry-run) still run. The real binaries
  #     stay reachable by store path, so this stops mistakes, not bypasses.
  #  2) devbox-gc: frees real space by deleting only dead paths that exist
  #     only in the upper layer, never one that is also in the host's store.
  #  3) devbox-store-heal (below): every boot, before /nix/store is mounted,
  #     drops whiteouts and upper copies of host paths from the overlay, so
  #     if a GC ever gets past 1), a restart brings the VM back.
  # The overlay only holds a rebuildable cache of in-guest builds: when it
  # fills, `devvm-reset-overlay` on the host wipes it.

  # Store paths are immutable and named by hash, so a top-level entry in the
  # upper layer never needs to hide or replace the host's copy: a whiteout
  # there is always GC damage, and an upper copy of a host path is identical
  # to it. Removing both is crash-safe: a half-removed upper directory merges
  # with the complete lower one, and upper-only paths (in-guest builds) are
  # never touched. The 2026-12-18 recovery removed 53141 whiteouts and 1290
  # duplicate copies. Its count lands in the guest's journal:
  # `journalctl -b -u devbox-store-heal`.
  boot.initrd.systemd.services.devbox-store-heal = {
    description = "Unhide host store paths in the /nix/store overlay";
    wantedBy = [ "sysroot-nix-store.mount" ];
    before = [ "sysroot-nix-store.mount" ];
    unitConfig = {
      DefaultDependencies = false;
      RequiresMountsFor = "/sysroot${lowerStore} /sysroot${config.microvm.writableStoreOverlay}";
    };
    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = "15min";
    };
    script = ''
      upper=/sysroot${upperStore}
      lower=/sysroot${lowerStore}
      [ -d "$upper" ] || exit 0
      shopt -s nullglob dotglob
      whiteouts=0 copies=0 failed=0
      # One entry failing to go (I/O error…) mustn't stop the rest: no set -e.
      for e in "$upper"/*; do
        name=''${e##*/}
        if [ -c "$e" ]; then
          if ${pkgs.coreutils}/bin/rm -f -- "$e"; then
            whiteouts=$((whiteouts + 1))
          else
            failed=$((failed + 1))
          fi
        elif [ -e "$lower/$name" ] || [ -L "$lower/$name" ]; then
          if ${pkgs.coreutils}/bin/rm -rf -- "$e"; then
            copies=$((copies + 1))
          else
            failed=$((failed + 1))
          fi
        fi
      done
      echo "store overlay: removed $whiteouts whiteouts and $copies upper copies of host paths ($failed failed)"
    '';
  };

  # ---- In-guest networking -------------------------------------------------
  networking.useNetworkd = true;
  systemd.network.enable = true;
  systemd.network.networks."10-usernet" = {
    matchConfig.Type = "ether";
    # Real NICs only: a veth is Type=ether too, and networkd would claim every
    # docker veth and pull it off its bridge, so no bridge network (kind's
    # included) is reachable. Kind=!* matches links with no kind, as NixOS's
    # own 99-ethernet-default-dhcp does.
    matchConfig.Kind = "!*";
    networkConfig.DHCP = "yes";
  };
  boot.kernelModules = [
    "virtio_balloon" # free-page-reporting (udev would autoload it; be explicit)
  ];

  # The home-dev volume mounts as a fresh, root-owned ext4 at /home/dev, so the
  # `dev` user (and home-manager activation) can't write to its own home. chown
  # it via tmpfiles, which runs after the mount. Without this, first-boot
  # home-manager fails and `gh auth login` / mkdir hit "permission denied".
  systemd.tmpfiles.rules = [
    "d /home/dev 0700 dev users - -"
  ];

  # VM has no LAN footprint. Personal-tailnet inbound arrives via loopback
  # (userspace daemon, see tailnets.nix) and never meets these rules; they
  # matter only for rowlett's loopback forwards, which land on the slirp NIC.
  networking.firewall.enable = true;
  networking.firewall.allowedTCPPorts = [
    22
    3389
  ];
  # mosh for resilient shells into the VM over the tailnet (survives roaming /
  # flaky links). Installs mosh system-wide and opens its UDP range
  # (60000-61000); no LAN footprint here, so it's safe. Pair with tmux for
  # persistence: `mosh dev@devbox -- tmux new -A -s main`.
  programs.mosh.enable = true;

  # ---- Tailscale -----------------------------------------------------------
  # The personal tailnet daemon (userspace, inbound door) lives in
  # ./tailnets.nix, together with the reasoning for its mode.

  # ---- Desktop over RDP ----------------------------------------------------
  services.xserver.enable = true;
  services.xserver.desktopManager.xfce = {
    enable = true;
    enableScreensaver = false;
  };
  # A remote desktop should remain usable when idle or after reconnecting.
  # XFCE's power manager is installed only when powerManagement is enabled.
  powerManagement.enable = false;
  services.xserver.xkb.layout = "us";
  # No display-manager: xrdp starts its own X server per session. NixOS would
  # otherwise default to lightdm, which (since the GPU section gave the VM a
  # virtio-gpu output) runs an X server + greeter on a screen nobody sees.
  services.xserver.displayManager.lightdm.enable = false;
  services.xrdp = {
    enable = true;
    defaultWindowManager = toString (
      pkgs.writeShellScript "devbox-xfce-session" ''
        # xrdp starts a fresh X server; disable its own blanking/DPMS as well.
        ${pkgs.xset}/bin/xset s off
        ${pkgs.xset}/bin/xset -dpms
        # xrdp runs this instead of NixOS's xsession wrapper, which is what
        # normally hands the session's display to the systemd user manager
        # and D-Bus activation. Without it, D-Bus-activated helpers start with
        # no DISPLAY: xdg-desktop-portal-gtk died with "cannot open display",
        # so portal file choosers (Zed's Open Folder / Open File) never
        # appeared. XDG_CURRENT_DESKTOP makes xdg-desktop-portal pick
        # xfce-portals.conf. The user manager outlives RDP sessions (linger),
        # so also clear the gtk backend's start limit from earlier failures
        # and restart the portals if a previous session left them running
        # (they read the display and desktop when they start).
        export XDG_CURRENT_DESKTOP=XFCE
        ${pkgs.dbus}/bin/dbus-update-activation-environment --systemd \
          DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
        ${config.systemd.package}/bin/systemctl --user reset-failed xdg-desktop-portal-gtk.service
        ${config.systemd.package}/bin/systemctl --user try-restart \
          xdg-desktop-portal.service xdg-desktop-portal-gtk.service
        exec ${pkgs.xfce4-session}/bin/xfce4-session
      ''
    );
    openFirewall = true; # opens 3389 (safe; no LAN — see note above)
  };

  # ---- Users ---------------------------------------------------------------
  users.users.dev = {
    isNormalUser = true;
    description = "dev";
    extraGroups = [
      "wheel"
      "docker"
    ];
    shell = pkgs.zsh;
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICHR4q3amhKDhCF6+xa3oTXJX2ycN503+cEo/gpnOkFt git@chrismiller.xyz"
    ];
    # xrdp authenticates the RDP session via PAM, so `dev` needs a password.
    # Only reachable over the tailnet; `passwd` to change after first login
    # (or move to hashedPassword/agenix later). Terminal/agent access is
    # SSH-key + tailnet, so this password is only the RDP login gate.
    initialPassword = "devbox";
    # Keep `dev`'s systemd user manager — and with it gpg-agent and its 48 h
    # passphrase cache (see GnuPG below) — running when the last SSH session
    # logs out, instead of tearing it down and re-locking every key.
    linger = true;
  };
  security.sudo.wheelNeedsPassword = false;
  programs.zsh.enable = true;

  # Serial-console autologin (ttyS0): break-glass + first-boot setup, before
  # tailscale or SSH keys are usable. `sudo tailscale up`, `gh auth login`.
  services.getty.autologinUser = "dev";

  # ---- SSH (tailnet + loopback forward) ------------------------------------
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
    settings.KbdInteractiveAuthentication = false;
  };

  # ---- GnuPG + SSH agent ---------------------------------------------------
  # ONE agent for both: gpg-agent serves the GPG keys in /home/dev/.gnupg and,
  # as the SSH agent (SSH_AUTH_SOCK = its ssh socket), the SSH keys listed in
  # ~/.gnupg/sshcontrol — all copied from rowlett onto the persistent volume,
  # same setup as the hosts (../configuration.nix). Each key unlocks for 48 h:
  # the default-* TTLs are idle timeouts (reset on every use), the max-* ones
  # the absolute cap from first unlock. pinentry is XFCE's default
  # pinentry-gtk2 in the RDP session, curses over plain SSH (the module's
  # ssh_config `updatestartuptty` hook points it at the calling terminal).
  # The cache lives in the agent's memory, so a VM restart re-locks everything.
  # The competing agents are switched off: xfce4-session's own ssh-agent in
  # ./desktop.nix, gnome-keyring's gcr-ssh-agent here.
  # Git signs commits with the GPG key (see /etc/gitconfig below), so a
  # commit while that key is locked pops this pinentry. pinentry-timeout
  # bounds the wait: an unanswered prompt (an agent committing while Chris is
  # away, or a popup on an RDP session nobody is looking at) gives up after
  # 60 s, and the commit fails with "gpg failed to sign the data" instead of
  # hanging forever. `gpg-unlock` (Tooling) unlocks the key up front.
  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
    settings = {
      default-cache-ttl = 172800; # 48 h
      max-cache-ttl = 172800;
      default-cache-ttl-ssh = 172800;
      max-cache-ttl-ssh = 172800;
      pinentry-timeout = 60;
    };
  };
  services.gnome.gcr-ssh-agent.enable = false;

  # ---- Git: HTTPS via gh / fj; GPG-signed commits ---------------------------
  # System-wide defaults; ~/.gitconfig stays writable so `gh auth setup-git`
  # and agents can adjust freely. Identity matches the hosts
  # (../../common/git.nix): the personal account.
  # Unlike the hosts, every commit is GPG-signed with `signingKey` (above);
  # the agent's 48 h cache + pinentry-timeout (GnuPG above) keep that from
  # wedging agent-driven commits. Tags are only signed when asked (`tag -s`).
  # For GitHub / Forgejo to show "Verified", the public key must be on both
  # accounts (`gpg --armor --export ${signingKey}`).
  # url.insteadOf routes any git@github.com: / git@git.realliance.net: remote
  # through HTTPS+gh / HTTPS+fj, since git should never use the
  # passphrase-protected SSH keys in ~/.ssh (mirrors ../../common/git.nix on
  # the hosts; the fj side is ../forgejo.nix).
  environment.etc."gitconfig".text = ''
    [init]
        defaultBranch = main
    [user]
        name = Christopher Miller
        email = git@chrismiller.xyz
        signingkey = ${signingKey}
    [gpg]
        program = ${gpg}
    [commit]
        gpgsign = true
    [tag]
        gpgSign = false
    [push]
        autoSetupRemote = true
    [url "https://github.com/"]
        insteadOf = git@github.com:
        insteadOf = ssh://git@github.com/
    [credential "https://github.com"]
        helper = !${pkgs.gh}/bin/gh auth git-credential
    [credential "https://gist.github.com"]
        helper = !${pkgs.gh}/bin/gh auth git-credential
    [url "https://${forgejo.host}/"]
        insteadOf = git@${forgejo.host}:
        insteadOf = ssh://git@${forgejo.host}/
    [credential "https://${forgejo.host}"]
        helper = ${forgejo.credentialHelper pkgs}
  '';

  # Jujutsu (`jj`, installed in ./home.nix): same identity and key as git,
  # but signed when pushed rather than when written. jj rewrites the
  # working-copy commit on almost every command, so write-time signing would
  # run gpg on every `jj status`, and with the key locked wait out the 60 s
  # pinentry each time. sign-on-push signs your unsigned mutable commits at
  # `jj git push`, so pushed history is signed like git's (and a locked key
  # fails the push the same way: `gpg-unlock`, then retry). Remote operations
  # run the `git` CLI, so /etc/gitconfig's HTTPS rewrites and gh/fj
  # credential helpers apply. System-level like /etc/gitconfig, so
  # `jj config set --user` stays writable.
  environment.etc."jj/config.toml".text = ''
    [user]
    name = "Christopher Miller"
    email = "git@chrismiller.xyz"

    [signing]
    behavior = "drop"
    backend = "gpg"
    key = "${signingKey}"
    backends.gpg.program = "${gpg}"

    [git]
    sign-on-push = true
  '';

  # Firefox as a NixOS program (not a bare package) so policies can be
  # attached declaratively — the personal-tailnet PAC in ./tailnets.nix.
  programs.firefox.enable = true;

  # Lets downloaded, dynamically linked binaries run (NixOS has no
  # /lib64/ld-linux-x86-64.so.2): language servers and other helpers Zed
  # fetches for its extensions, prebuilt npm/pip/cargo binaries. Without it
  # they fail with "Could not start dynamically linked executable". Same as
  # rowlett and celebi.
  programs.nix-ld.enable = true;

  # ---- Tooling -------------------------------------------------------------
  environment.systemPackages = with pkgs; [
    # store GC guard + its safe replacement (see "Store GC" above)
    (lib.hiPrio nixGcGuard)
    devboxGc
    # git + github (HTTPS auth via gh)
    git
    git-lfs
    gh
    # Firefox comes via programs.firefox so ./tailnets.nix can attach a PAC;
    # Kitty and Chromium are provided by Home Manager.
    # desktop apps + panel plugins (launchers wired up in ./home.nix, panels in ../xfce)
    thunar # file manager ("directory")
    xfce4-whiskermenu-plugin # searchable app menu
    xfce4-taskmanager # system monitor (resource-capped VM)
    xfce4-screenshooter # screenshots
    # clipboard bits (RDP cliprdr does text+image; these help CLI + xfce)
    xfce4-clipman-plugin
    xclip
    xsel
    # dev baseline
    curl
    wget
    htop
    btop
    # tmux is provided per-user with config via home-manager (common/tmux.nix)
    neovim
    ripgrep
    jq
    fd
    tree
    file
    unzip
    docker-compose
    # vulkaninfo / vkcube: check the Venus GPU (see GPU above) is the one
    # picked (`vulkaninfo --summary` should list "Virtio-GPU Venus"). Its
    # RADV "failed to initialize winsys" warnings are harmless: that is the
    # guest's own AMD driver finding no amdgpu device, only virtio-gpu.
    vulkan-tools
    # ---- cache hygiene ----
    # sccache bounds the Rust compile cache (LRU auto-eviction at the cap set
    # in sessionVariables below); cargo-cache trims the registry/git caches.
    sccache
    cargo-cache
    # On-demand deep prune: docker, cargo registry, and any
    # git-IGNORED build dirs under /home/dev (target/.cargo-target/node_modules
    # only — never touches tracked files, same rule as the host cleanup).
    (pkgs.writeShellScriptBin "dev-prune" ''
      set -euo pipefail
      echo "== docker ==";        docker system prune -af || true
      echo "== cargo registry ==";cargo cache --autoclean || true
      echo "== sccache ==";       sccache --show-stats 2>/dev/null || true
      echo "== git-ignored build caches under /home/dev =="
      ${pkgs.findutils}/bin/find /home/dev -type d \
        \( -name node_modules -o -name target -o -name .cargo-target \) -prune 2>/dev/null \
      | while read -r d; do
          p=$(dirname "$d")
          if git -C "$p" check-ignore -q "$d" 2>/dev/null; then
            echo "  clearing $d"; rm -rf "$d"
          fi
        done
      echo "== usage =="; df -h /home/dev
    '')
    # Unlock the commit-signing key into gpg-agent's 48 h cache (GnuPG above)
    # by signing a throwaway message — prompts for the passphrase if locked.
    # Run it once after the VM boots so agent commits sign without a pinentry.
    (pkgs.writeShellScriptBin "gpg-unlock" ''
      set -euo pipefail
      # gpg's stdin is the pipe below, so point pinentry at this terminal.
      if [ -z "''${GPG_TTY:-}" ] && tty -s; then export GPG_TTY="$(tty)"; fi
      echo unlock | ${gpg} --quiet --clearsign --local-user ${signingKey} >/dev/null
      echo "signing key unlocked for 48 h"
    '')
    (pkgs.writeShellScriptBin "dev-usage" ''
      set -euo pipefail
      df -h /home/dev
      echo "-- largest dirs under /home/dev --"
      du -sh /home/dev/* 2>/dev/null | sort -rh | head -20
    '')
    # Repair the dev user's shell after a disk-full / corruption event WITHOUT
    # touching the VM. Clears only regenerable zsh runtime state (never the
    # shell history) and re-runs home-manager activation, which relinks every
    # managed dotfile from the read-only store. Run it INSIDE the VM
    # (`ssh dev@devbox`, then `dev-fix-shell`) when the prompt/completion breaks
    # but the VM still boots. If the VM won't boot at all (corrupt store
    # overlay), use the host's `devvm-reset-overlay` instead. If the
    # activation step fails, `journalctl -u home-manager-dev` has the reason —
    # for weeks it was an xfconf-vs-home-manager file collision that
    # `home-manager.overwriteBackup` (flake.nix) now resolves.
    (pkgs.writeShellScriptBin "dev-fix-shell" ''
      set -euo pipefail
      echo "== clearing regenerable zsh state (history is kept) =="
      rm -rf "$HOME/.zplug" "$HOME/.cache/gitstatus" "$HOME/.cache/p10k"* \
             "$HOME"/.zcompdump* "$HOME/.zcompcache" 2>/dev/null || true
      echo "== re-running home-manager activation (relinks managed dotfiles) =="
      sudo systemctl restart home-manager-dev.service
      echo "== done — run 'exec zsh' or open a new terminal for a clean shell =="
    '')
  ];

  # sccache config: cap the compile cache so it self-evicts (LRU) instead of
  # growing unbounded. Lives on the persistent dev volume. RUSTC_WRAPPER makes
  # cargo route through it automatically; unset per-project if a build dislikes
  # it.
  #
  # CARGO_BUILD_JOBS: cargo defaults to one job per vCPU (12), and every agent
  # runs its own cargo, so three agents make 36 concurrent rustc/link jobs in
  # 16 GiB (see OOM above). 6 caps three agents at 18 and halves a solo build's
  # peak. Env beats any .cargo/config.toml `build.jobs`; `-j` still overrides.
  environment.sessionVariables = {
    RUSTC_WRAPPER = "sccache";
    SCCACHE_DIR = "/home/dev/.cache/sccache";
    SCCACHE_CACHE_SIZE = "30G";
    CARGO_BUILD_JOBS = "6";
  };

  # ---- Docker (rootful; data on the persistent dev volume) -----------------
  virtualisation.docker = {
    enable = true;
    autoPrune.enable = true;
    daemon.settings.data-root = "/home/dev/.docker";
  };

  # ---- Self-healing --------------------------------------------------------
  systemd.services.xrdp.serviceConfig.Restart = lib.mkDefault "on-failure";
  systemd.services.xrdp.serviceConfig.RestartSec = lib.mkDefault "3s";

  # ---- Shutdown ------------------------------------------------------------
  # The `dev` user's `systemd --user` instance never stops cleanly under an RDP
  # session (gvfs FUSE / xfce user services) and holds the ENTIRE shutdown for
  # user@.service's default 120 s stop timeout: 2026-09-21 console trace,
  # "Stopping User Manager for UID 1000" 09:06:40 → next line 09:08:41. Until
  # it dies, /home/dev can't unmount, so every `devvm-down` paid those two
  # minutes (and before the host-side TimeoutStopSec was raised, got SIGKILLed
  # mid-unmount instead). Nothing here needs the grace: the session scope has
  # already been SIGTERMed by this point, repos live on ext4, and tmux/editors
  # die with the VM regardless. Cap it.
  systemd.services."user@" = {
    overrideStrategy = "asDropin";
    serviceConfig.TimeoutStopSec = "30s";
  };
}
