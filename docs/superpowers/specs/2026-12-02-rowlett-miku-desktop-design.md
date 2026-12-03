# rowlett: celebi's desktop in Miku teal, per-host accents, Restart to Windows, LBP2 — design

Date: 2026-12-02

## Why

celebi got a desktop remix in November (glass top bar, auto-hiding dock,
vicinae launcher, Catppuccin Macchiato **mauve** everywhere, "Miffy"). Chris
likes it and wants rowlett to get the same treatment, but with its own
identity: rowlett leans into **Miku**, which for now means colour — Catppuccin
Macchiato with the **teal** accent. Along the way:

- the two XFCE desktops (devbox's own desktop, and rowlett's separate xrdp
  session) get one shared, lightweight, themed design instead of two
  hand-kept copies;
- `~/bootwindows.sh` / `~/windowsboot.sh` become a real "Restart to Windows"
  menu entry;
- rowlett gets the LittleBigPlanet 2 setup celebi has.

Success: sitting at rowlett feels like celebi's desktop, in teal, on the big
screen, with nothing laptop-specific; from celebi, a fullscreen Remmina window
into rowlett (teal) or devbox (green) is recognisable at a glance; celebi and
wailmer look exactly as they do today.

## Goals

1. **Per-host accent.** One setting per host picks the Catppuccin Macchiato
   accent. celebi and wailmer stay **mauve** (the default), rowlett is
   **teal**, the devbox VM is **green**. Everything that currently hard-codes
   mauve reads the setting instead (list under Design → Accent).
2. **rowlett Plasma desktop** in celebi's style, teal:
   - glass top bar on the **main 1440p screen** (DP-2): snowflake system menu
     on the left, tailnet menu, tray, clock on the right;
   - celebi's floating auto-hiding dock on the same screen;
   - **one workspace**: no named virtual desktops, no pager, no Ctrl+N
     desktop jumps, no Remmina-to-desktop window rules;
   - the portrait screen (DP-1, 1080×1920) has no panels;
   - wallpaper stays `/home/chris/Pictures/Wallpapers/center.jpg` on both
     screens and on the lock screen;
   - vicinae launcher, Glass app style, Darkly decoration, Atkinson
     Hyperlegible Next, Papirus-Dark (teal folders), Bibata cursor, Catppuccin
     login screen (teal), and the themed apps (Firefox, Spotify, Element,
     Discord/Vencord, Telegram) — all as on celebi, in teal.
3. **Restart to Windows** from the snowflake menu and from the app launcher,
   with a confirmation, no password prompt, and no hard-coded boot number.
4. **XFCE, one design, two places**: the devbox VM's desktop (green) and
   rowlett's xrdp session (teal) share one module: Catppuccin GTK + xfwm4
   theme in the host accent, a layout echoing the Plasma one (top bar + dock),
   flat and lightweight for RDP.
5. **LBP2 on rowlett**, using the disc image already copied to
   `~/Desktop/LittleBigPlanet2.iso` (its SHA-1 was checked: it matches the
   hash pinned in `common/ps3/lbp2.nix`), so nothing large is downloaded.

## Non-goals

- **Audio / "music flair"** — parked; Chris is still thinking about it. Do not
  touch the audio stack (rowlett runs the patched plasma-pa from
  `packages/plasma-pa-patched`; see the Oct 1 audio notes).
- No Miku imagery beyond the existing wallpaper (no Miku cursor, sounds,
  icons, login art).
- No changes to celebi's or wailmer's look or behaviour.
- KRdp was considered and **rejected**: rowlett keeps xrdp + XFCE so it can
  be logged into remotely right after a reboot.
- Windows does not get added to the systemd-boot menu (see Approaches).
- The fastfetch Pokédex is already right on rowlett (Rowlet, No.722) and its
  colours stay per-Pokémon (Rowlet stays peach), as on celebi.

## Anti-goals (it fails even if it technically works when…)

- celebi or wailmer render differently after the refactor (any colour, panel,
  shortcut or app theme change there is a regression).
- rowlett's Plasma GTK settings get clobbered by the XFCE theming (GTK apps in
  the *Plasma* session turn Catppuccin-GTK or lose Breeze), or vice versa.
- Tapping a modifier on rowlett pops the launcher (see Constraints →
  keyboard).
- "Restart to Windows" reboots without asking, prompts for a password, or
  boots the wrong entry if firmware entries get renumbered.
- A rowlett switch silently restarts a busy devbox (see Constraints).
- The disc image gets downloaded again, or the art in `center.jpg` ends up
  in the (public) repo.

## Constraints

- **Public repo** (`github.com/ChristopherJMiller/nixos-configs`): the
  wallpaper must stay referenced by its home path, never copied into the
  repo or store. Hence the SDDM login screen gets a **plain Catppuccin
  background** (SDDM can't read `/home/chris`), while the desktop and lock
  screen use the path string.
- **Keyboard on rowlett**: `ctrl:swap_lwin_lctl` swaps left Win and left Ctrl,
  so KDE's "Meta" is the physical left Ctrl key. celebi binds vicinae to a
  bare Meta tap and Meta+Space; on rowlett that would fire on every lone Ctrl
  tap. rowlett keeps its current launcher chord **Ctrl+Space** (physical
  Win+Space) for vicinae, with no modifier-only binding and Meta's
  modifier-only shortcut left cleared.
- **GTK settings are shared between rowlett's two sessions** (`~/.config/gtk-3.0`,
  `gtk-4.0`). Plasma's kde-gtk-config owns them. On rowlett the XFCE theme
  must be applied through **xfconf** only (`xsettings`, `xfwm4` channels —
  xfsettingsd's XSETTINGS override settings.ini inside the XFCE session), not
  home-manager's `gtk.*` or `home.pointerCursor`. The devbox VM has no Plasma,
  so it keeps using `gtk.*` as today.
- **devbox restarts on rowlett switches**: microvm.nix restarts a running
  devbox when its closure changes (`restartIfChanged`), and devbox's accent
  lives in its closure. Changes that touch the guest should land when Chris
  says the devbox can restart (or while it is down); stop is slow by design
  (TimeoutStopSec 10 min, clean unmounts matter — see `devvm-*` aliases).
- **Glass KWin effects** are built against the exact KWin; a KWin bump needs a
  relogin (same as celebi). Panel/theme changes from plasma-manager apply at
  the next Plasma login.
- **Disk**: rowlett's root is at 72 % (240 GB free). The ISO adds ~20 GB to the
  store; the Desktop copy can be deleted afterwards (Chris's call).
- Only Chris can switch rowlett and celebi (sudo). Builds can be checked
  without switching.

## Approaches (decided with Chris)

**Sharing celebi's desktop** — options were (A) one shared desktop module
with switches for every host difference, (B) copy celebi's files into rowlett,
(C) share what's identical, keep layout per host. **Picked C.** The hosts
differ in enough ways (desktops, battery glass, screens, keyboard) that A turns
into a module of flags; B drifts, which is exactly what happened with the two
XFCE panel files.

**Restart to Windows** — options were (A) a proper version of the current
script: firmware BootNext set by a system service, found by name; (B) put
Windows in systemd-boot's menu by chain-loading the other disk's ESP through
an EFI shell (`boot.loader.systemd-boot.windows`). **Picked A.** B needs a
one-time manual step in the EFI shell to find the disk handle and can break
when disks are added or reordered; copying Microsoft's boot files onto
rowlett's ESP was ruled out too (they go stale after Windows updates).

**Remote access to rowlett** — options were (A) KRdp (shares the real Plasma
session, drops xrdp + XFCE from rowlett) and (B) keep xrdp + a themed XFCE
session. **Picked B**: remote login has to work straight after a reboot.

**devbox accent** — green (picked over pink, peach, keeping mauve): distinct
from celebi's mauve and rowlett's teal inside a fullscreen remote window.

## Design

### Accent (all hosts)

- A NixOS option, e.g. `fleet.theme.accent` (enum of Catppuccin accent names,
  default `"mauve"`), in a new shared module imported by
  `common/configuration.nix` and by `common/devbox/guest.nix`. Set
  `"teal"` in `hosts/rowlett/configuration.nix` and `"green"` in the devbox
  guest. home-manager modules read it through `osConfig` (as `fetch.nix`
  already reads `osConfig.networking.hostName`). The SDDM theme needs it at
  the NixOS level, which is why it isn't a home-manager-only option.
- One shared Catppuccin Macchiato palette attrset (all 14 accents + base
  colours) replaces the `colors` set local to `common/terminal.nix`, plus an
  `accent` hex derived from the option.
- Everything that hard-codes mauve today switches to the accent:
  - `common/terminal.nix`: kitty active tab, fzf hl/prompt/pointer/spinner,
    delta file-style;
  - `common/terminal-prompt.zsh`: the `NIX_SHELL` badge and p10k prompt char
    (`#c6a0f6` literals — needs templating or an env/zsh variable);
  - `common/obsidian.nix`: the default `.ctp-accent-*` class;
  - `common/fastmail.nix`: Thunderbird theme `.xpi` (catppuccin/thunderbird
    ships `macchiato-<accent>.xpi`) and the userChrome accent;
  - `common/catppuccin-macchiato-mauve.soc` (LibreOffice palette): generate per
    accent or leave mauve — builder's choice, low value;
  - `common/devbox/desktop.nix` → the shared XFCE theme (below).
  - `common/fetch.nix` is **unchanged** (Pokémon colours, not the accent).
- Accent-specific upstream assets need their teal (and, for devbox, green)
  variants pinned with hashes: Firefox `catppuccin_macchiato_<accent>.xpi`,
  Element `element.catppuccin.com/macchiato/<accent>.json` (re-apply celebi's
  contrast overrides on top), Telegram `.tdesktop-palette`, Vencord
  `catppuccin-macchiato-<accent>.theme.css`, Thunderbird `.xpi`. Keep the
  mauve files where celebi uses them today.

### Shared Plasma pieces (moved from `hosts/celebi/` to `common/`)

Moved, parameterised where noted, and imported by both celebi and rowlett:

- `system-menu.nix` — gains an `extraEntries` (or similar) parameter so
  rowlett can add "Restart to Windows…".
- `tailnet-menu.nix` — the `remotes` list becomes a parameter, and so do the
  tailscale on/off switch and exit-node picker (see rowlett below).
- `obsidian-launcher.nix`, `remmina.nix` (fullscreen, KWallet passwords, dark
  Remmina), `discord.nix`, `app-themes.nix` (now accent-aware).
- The theme bits of `plasma.nix`: the `celebi-glass` Plasma style (rename to
  something host-neutral), the glass-title-bar colour scheme (built from
  `catppuccin-kde` with the host's accent), vicinae theme (accent hex),
  Glass/Darkly/glassrc/kwinrc effect settings, fonts, cursor, Magic Lamp,
  notifications over fullscreen, KRunner at top.
- The NixOS side from `hosts/celebi/configuration.nix`: better-blur-dx,
  kwin-glass, glass-style, darkly, plasma-panel-colorizer, catppuccin-sddm
  (accent from the option; background optional), bibata-cursors, Atkinson
  Hyperlegible Next as default sans.

celebi keeps in its own `plasma.nix`: its four named desktops and pager,
Ctrl+N jumps, Remmina window rules, the Meta/Meta+Space vicinae binding, the
battery-aware `glass-power` + powerdevilrc, its wallpaper and its dock list.
**celebi must come out the same** — verify by comparing its generated
config before and after (e.g. home-manager files / `kwinrc`, plasma-manager
scripts, Remmina prefs, theme outputs), not just "it builds".

### rowlett Plasma

- `hosts/rowlett/home.nix` drops `common/plasma.nix`'s default bottom panel
  for its own panels (via the shared module's `panels` parameter):
  - **Top bar** (screen = DP-2): Panel Colorizer glass, snowflake menu, spacer,
    tailnet menu, system tray, clock — like celebi's, minus the pager. Tray:
    celebi's list minus laptop-only items (battery, brightness), plus
    rowlett's current `org.kde.plasma.nightcolorcontrol`; Trayscale and
    Remmina hidden as on celebi.
  - **Dock** (screen = DP-2): celebi's floating, auto-hiding, fit-width dock
    with rowlett's current launchers (browser, file manager, kitty, VS Code,
    Spotify, Discord, Element, Telegram, Slack).
  - Portrait DP-1: no panels.
- Glass effect at celebi's **AC** strengths permanently (no powerdevil
  script).
- `virtualDesktops = 1`; no pager, no desktop shortcuts, no window rules.
- vicinae on **Ctrl+Space** only (Constraints → keyboard). Favourites as on
  celebi. Kickoff favourites (ChatGPT, Claude) can go — Kickoff isn't in the
  bar any more — or stay harmlessly; builder's call.
- Tailnet menu remotes: **devbox** and **mac-studio** (no "rowlett"); all
  with desktop 0. *Builder-proposed, see "Calls made":* hide the tailscale
  on/off switch and the exit-node picker on rowlett, and don't add
  `--operator=chris` there.
- Wallpaper and lock screen: the `center.jpg` path string. SDDM: Catppuccin
  Macchiato teal, plain background, Bibata cursor.
- Clean-ups the move requires in `hosts/rowlett/home.nix` / `flake.nix`:
  remove the duplicate `spotify`, `element-desktop`, `discord`, `firefox`
  packages and the managed `~/.config/discord/settings.json` (discord.nix
  deliberately doesn't manage it); give rowlett's home-manager the
  `spicePkgs` + `vencord-latest` special args and the spicetify shared module
  celebi has.
- One-time manual steps after the first switch (document them): pick the
  Catppuccin theme in Firefox's add-ons, Teal in Spotify's theme settings, the
  palette file in Telegram, tick "Save password" once per Remmina host; log
  out and back in.

### Restart to Windows (rowlett)

- A NixOS `systemd` oneshot service (e.g. `reboot-to-windows.service`) whose
  script finds the firmware entry labelled exactly `Windows Boot Manager` in
  `efibootmgr` output (today `Boot0001`, on `sda1`), fails with a clear
  message if it's missing or ambiguous, sets it with `efibootmgr --bootnext`,
  then `systemctl reboot`.
- **Local only** (Chris's pick): rebooting into Windows also takes devbox
  down, and neither comes back until someone at the machine boots NixOS
  again, so it must only work at rowlett itself.
  - A polkit rule lets `chris` start **that unit only**, without a password,
    **only from a local, active session** (`subject.local && subject.active`,
    i.e. the Plasma session on seat0). From SSH or the xrdp session the rule
    returns NO outright — refused, no password prompt.
  - The launcher entry is `OnlyShowIn=KDE`, so it doesn't appear in rowlett's
    XFCE whisker menu; the snowflake menu only exists in Plasma anyway.
- Snowflake menu entry **"Restart to Windows…"** next to Restart…/Shut Down…,
  and a launcher entry ("Windows", Papirus has a Windows logo icon). Both ask
  for confirmation first (kdialog or a small QML confirm — builder's choice)
  and then start the unit.
- After it's confirmed working, `~/bootwindows.sh` and `~/windowsboot.sh` can be
  deleted — ask Chris first, they're outside the repo.
- Out of scope but worth mentioning to Chris: firmware entry `Boot0000`
  "Rowlett" is a stale Arch Linux entry on `sda1`.

### XFCE (devbox desktop + rowlett xrdp session)

- One shared module (e.g. `common/xfce/`) replacing `common/devbox/xfce-panel.nix`,
  `hosts/rowlett/xfce-panel.nix` and the theme half of
  `common/devbox/desktop.nix`:
  - **Theme**: the existing Catppuccin GTK build with rendered xfwm4 assets,
    parameterised by accent (`catppuccin-macchiato-<accent>-standard`),
    Papirus-Dark with accent folders, Atkinson Hyperlegible Next, Bibata.
    Applied via xfconf `xsettings`/`xfwm4` on both hosts; via `gtk.*` and
    `home.pointerCursor` additionally on devbox only.
  - **Flat and light**: xfwm4 compositing off (rowlett's session currently has
    it on), no transparency, no animations.
  - **Layout echoing Plasma**: a top panel (whisker menu with the Nix
    snowflake icon on the left; systray + clock on the right) and a bottom
    dock-like panel (per-host launchers + window buttons), always visible
    (auto-hide at a screen edge is awkward inside a windowed Remmina).
    Desktop background: solid Catppuccin base, no image.
  - **Host identity at a glance** (Chris's pick): the whisker button on the
    top panel shows the snowflake plus the **host name** (`rowlett` /
    `devbox`) in the host's accent colour, and the top panel carries a thin
    **accent-coloured line** along its bottom edge. Small highlights alone
    weren't enough: Macchiato teal (#8bd5ca) and green (#a6da95) are close.
    No accent title bars and no tinted background.
  - **Per-host inputs**: accent (from the option), launcher list, extra
    plugins (devbox keeps clipman, task manager, screenshot launchers).
- Everything else devbox-specific in `desktop.nix` (screensaver/power off,
  helpers.rc, ssh-agent off) and rowlett's xrdp wrapper stay where they are.

### LBP2 (rowlett)

- `hosts/rowlett/home.nix` imports `../../common/ps3` and
  `../../common/ps3/lbp2.nix` and sets `programs.ps3.enable = true`. Update
  the "celebi-only for now" comment in `hosts/celebi/home.nix`.
- Seed the disc image so the build never torrents it: copy/rename the
  Desktop file to the derivation name `LittleBigPlanet-2-USA-En-Fr-Es-Pt-.iso`
  and `nix-store --add-fixed sha1` it.
- The key: the module fetches Redump's key **zip** (fixed-output on the zip's
  sha256) and extracts the 16-byte key. Let the build fetch that small zip
  from the torrent as celebi did. Only if that stalls: change the key to a
  fixed-output of the extracted `.key` (via `fetchMinerva`'s `unzip`) so the
  Desktop `.key` can be seeded — note this changes celebi's derivation too.
- RPCS3's own one-time setup (RPCN, Beacon registration, controllers) is
  manual, as on celebi (see `common/ps3/lbp2.nix`).

## Calls made (for Chris to check)

- Dock on rowlett's main screen only; portrait screen bare.
- Login screen with a plain background (public repo; SDDM can't read home).
- vicinae on Ctrl+Space, no bare-modifier launcher, because of the Ctrl/Win
  swap.
- Tailnet menu on rowlett without on/off and exit nodes: a stray click
  would cut celebi's route to rowlett.
- Bibata cursor at rowlett's current size (24).
- XFCE dock always visible; solid background; compositing off.
- Fetch colours stay per-Pokémon (Rowlet peach).

## Left to the builder

- Option/module names and file layout under `common/`.
- How the prompt file gets the accent (templating vs a variable).
- Confirmation mechanism for Restart to Windows.
- Whether the LibreOffice palette follows the accent.
- How to prove celebi/wailmer are unchanged.
- Implementation order. Suggested: LBP2 (independent) → accent plumbing with
  celebi/wailmer verified unchanged → move celebi's shared pieces → rowlett
  Plasma → Restart to Windows → XFCE (lands when devbox may restart).

## Verification

- `nix build .#nixosConfigurations.{rowlett,celebi,wailmer}.config.system.build.toplevel`
  all succeed; celebi/wailmer generated configs compared before/after.
- On rowlett after switch + relogin: top bar and dock on DP-2 only, teal
  accent, `center.jpg` on both screens and the lock screen, Ctrl+Space opens
  vicinae, lone Ctrl taps do nothing, glass effects load.
- `fastfetch` still shows Rowlet; the shell prompt and kitty tabs are teal;
  on celebi they're still mauve.
- Restart to Windows: confirmation appears; cancelling does nothing;
  accepting boots Windows once, next boot returns to NixOS. Over SSH,
  `systemctl start reboot-to-windows` is refused without a password prompt
  (check with polkit's decision, not by actually rebooting), and the entry
  isn't in rowlett's XFCE menu.
- From celebi: Remmina into rowlett shows a teal XFCE session with the new
  layout and "❄ rowlett" plus a teal line on the top panel; into devbox, a
  green one with "❄ devbox". rowlett's Plasma GTK apps still look like
  Breeze-on-Catppuccin, not Catppuccin-GTK.
- LBP2 launches from the launcher on rowlett with no large download.
