# rowlett Miku desktop Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give rowlett celebi's glass Plasma desktop in Catppuccin Macchiato teal, make the accent a per-host setting (celebi/wailmer mauve, rowlett teal, devbox green), add a local-only "Restart to Windows", one shared themed XFCE setup for devbox + rowlett's xrdp session, and LBP2 on rowlett.

**Architecture:** A NixOS option `fleet.theme.accent` plus a shared Macchiato palette feed every themed module (home-manager reads it via `osConfig`). celebi's reusable desktop pieces move to `common/desktop/` (HM module with `fleet.desktop.*` options + a NixOS module + panel helper functions); each host keeps a short `plasma.nix` with only its layout. XFCE theming/panels move to `common/xfce/` with `fleet.xfce.*` options. "Tests" are bash scripts in `packages/tests/` (the repo's existing pattern) that assert on `nix eval` results and on a content fingerprint proving celebi/wailmer are unchanged.

**Tech Stack:** Nix flakes, NixOS 26.05, home-manager, plasma-manager, KDE Plasma 6.6 (KWin Glass, Darkly, Panel Colorizer, vicinae), XFCE 4.20 (xfconf, xfce4-panel, whiskermenu), systemd + polkit, efibootmgr, RPCS3 module `common/ps3`.

**Spec:** `docs/superpowers/specs/2026-12-02-rowlett-miku-desktop-design.md` (read it first; this plan argues from it).

## Global Constraints

- celebi and wailmer must not change. Proven by `bash packages/tests/hosts-unchanged.test.sh 4c79a214705d207a7e3a83382aaf2c7f3aeb1dca` after every task.
- Accent default `"mauve"`; rowlett `"teal"` (`#8bd5ca`); devbox `"green"` (`#a6da95`). Macchiato hex values in lowercase, exactly as in `common/terminal.nix` today.
- The repo is public: never copy `/home/chris/Pictures/Wallpapers/center.jpg` into the repo or store; reference it as the string path.
- Flakes only see tracked files: `git add` (or `git add -N`) every new file before any `nix eval`/`nix build`.
- Work on branch `rowlett-miku` off `main` (4c79a21). Commit steps run only once Chris has OK'd committing for this execution.
- Only Chris can switch hosts (`nixr` = `sudo nixos-rebuild switch --flake ~/nixos`). Agents build and eval; steps marked **Chris** are for him.
- Before any `nixr` on rowlett that changes the devbox guest (Tasks 2 and 8), ask Chris whether devbox may restart (`devvm-status`); a running devbox restarts on switch and its stop can take minutes.
- Do not touch rowlett's audio stack (`packages/plasma-pa-patched`, PipeWire config).
- rowlett keyboard has `ctrl:swap_lwin_lctl`: never bind a bare Meta tap on rowlett.

## Review Focus

1. **Accent with no pinned assets** (e.g. someone sets `"sky"` on a host with app themes) → evaluation must fail with a message naming the accent and the missing asset, not a cryptic attribute error. Test in Task 6.
2. **Restart to Windows from SSH/xrdp** → refused with no password prompt; at the Plasma seat → allowed. Test in Task 7 (`pkcheck` decision, no actual reboot).
3. **Firmware entries renumbered / duplicated / missing** ("Windows Boot Manager" twice, absent, inactive without `*`, label with suffix) → exact-label match only; missing/ambiguous exits non-zero with a message and does not reboot. Test in Task 7.
4. **rowlett Plasma GTK settings clobbered by XFCE theming** → rowlett HM must not enable `gtk.*` or `home.pointerCursor`. Test in Task 8.
5. **Lone left-Ctrl tap on rowlett opens the launcher** → rowlett vicinae keys are exactly `["Ctrl+Space"]` and `ModifierOnlyShortcuts.Meta = ""`. Test in Task 6.

---

### Task 1: LBP2 on rowlett

**Files:**
- Create: `packages/tests/rowlett-miku.test.sh`
- Modify: `hosts/rowlett/home.nix` (imports, `programs.ps3.enable`)
- Modify: `hosts/celebi/home.nix:207-210` (comment "celebi-only for now…" → note both hosts and the seeding command)

**Interfaces:**
- Produces: `packages/tests/rowlett-miku.test.sh` — bash test in the style of `packages/tests/update-desktop-debs.test.sh` (`check <desc> <expected> <actual>`, exits non-zero on any FAIL). Helper `ev <flake-attr-path>` = `nix eval --raw "$repo#$1"`, `evj <path> [--apply fn]` = JSON. Later tasks append checks to this file.

- [ ] **Step 1: Write the failing test**

```bash
check "lbp2 iso on rowlett is celebi's" \
  "$(ev nixosConfigurations.celebi.config.home-manager.users.chris.programs.ps3.games.lbp2.disc.iso.outPath)" \
  "$(ev nixosConfigurations.rowlett.config.home-manager.users.chris.programs.ps3.games.lbp2.disc.iso.outPath)"
check "ps3 enabled on rowlett" "true" "$(ev nixosConfigurations.rowlett.config.home-manager.users.chris.programs.ps3.enable)"
```

- [ ] **Step 2: Run it** — `bash packages/tests/rowlett-miku.test.sh` → FAIL (option missing on rowlett).
- [ ] **Step 3: Import `../../common/ps3` and `../../common/ps3/lbp2.nix` in `hosts/rowlett/home.nix`; set `programs.ps3.enable = true;`.** Update the celebi comment.
- [ ] **Step 4: Run tests** — `bash packages/tests/rowlett-miku.test.sh` → PASS; `bash packages/tests/hosts-unchanged.test.sh 4c79a21…` (from Task 2; skip here if Task 2 not done yet, run `nix eval --raw .#nixosConfigurations.celebi.config.system.build.toplevel.drvPath` and confirm it equals the value at 4c79a21 instead).
- [ ] **Step 5: Seed the disc image (no download).** Confirmed SHA-1 `fc50546cdcc42b9bf89032102420d2e4549d0d43` matches. `df -h /` first (needs ~20 GB).

```bash
ln ~/Desktop/LittleBigPlanet2.iso ~/LittleBigPlanet-2-USA-En-Fr-Es-Pt-.iso
nix-store --add-fixed sha1 ~/LittleBigPlanet-2-USA-En-Fr-Es-Pt-.iso   # prints the store path
rm ~/LittleBigPlanet-2-USA-En-Fr-Es-Pt-.iso
```
Expected: printed path equals the `iso.outPath` from Step 1.

- [ ] **Step 6: Build rowlett's HM generation** — `nix build --no-link .#nixosConfigurations.rowlett.config.home-manager.users.chris.home.activationPackage`. Expected: builds; the key zip comes from the Minerva torrent (small). If that fetch stalls >15 min, stop and report — the fallback (fixed-output on the extracted `.key`) changes celebi and needs Chris's OK.
- [ ] **Step 7: Commit** — `git add hosts/rowlett/home.nix hosts/celebi/home.nix packages/tests/rowlett-miku.test.sh && git commit -m "rowlett: LittleBigPlanet 2"`.
- [ ] **Step 8 (Chris):** `nixr`, then launch "LittleBigPlanet 2" from the launcher; do RPCS3's one-time setup per `common/ps3/lbp2.nix`. Deleting `~/Desktop/LittleBigPlanet2.iso` afterwards is Chris's call.

---

### Task 2: Per-host accent option + shared palette (terminal, prompt, Obsidian, Thunderbird)

**Files:**
- Create: `common/theme/palette.nix` — attrset of the 26 Catppuccin Macchiato colours (rosewater `#f4dbd6`, flamingo `#f0c6c6`, pink `#f5bde6`, mauve `#c6a0f6`, red `#ed8796`, maroon `#ee99a0`, peach `#f5a97f`, yellow `#eed49f`, green `#a6da95`, teal `#8bd5ca`, sky `#91d7e3`, sapphire `#7dc4e4`, blue `#8aadf4`, lavender `#b7bdf8`, text `#cad3f5`, subtext1 `#b8c0e0`, subtext0 `#a5adcb`, overlay2 `#939ab7`, overlay1 `#8087a2`, overlay0 `#6e738d`, surface2 `#5b6078`, surface1 `#494d64`, surface0 `#363a4f`, base `#24273a`, mantle `#1e2030`, crust `#181926`).
- Create: `common/theme/default.nix` — NixOS module.
- Create: `packages/tests/hosts-unchanged.test.sh`
- Modify: `common/configuration.nix` (import `./theme`), `common/devbox/guest.nix` (import `../theme`, set accent), `hosts/rowlett/configuration.nix` (set accent)
- Modify: `common/terminal.nix:11-27,131,164-169,196,51-52`, `common/obsidian.nix:1,38-44`, `common/fastmail.nix` (signature + xpi), `hosts/{celebi,rowlett,wailmer}/home.nix` (pass accent to fastmail; add `osConfig` to args where needed)

**Interfaces:**
- Produces (NixOS): `options.fleet.theme.accent : enum [rosewater flamingo pink mauve red maroon peach yellow green teal sky sapphire blue lavender]`, default `"mauve"`.
- Produces (Nix): `import ../theme/palette.nix` → attrset above; accent hex in HM = `palette.${osConfig.fleet.theme.accent}`.
- Produces: `common/fastmail.nix` takes `{ pkgs, betterbird, accent ? "mauve" }`; Thunderbird xpi table `{ mauve = "sha256-KzYS0s3RpZ7nvh6kph3Ync0ProIcR82sy64cqxuwHwE="; teal = "sha256-ipuKM+Y+70TVEZvgWGftAtlej11qGV5XFgOjqczTuPI="; }` (URL `…/themes/macchiato/macchiato-${accent}.xpi`, same rev `575ab278…`); derivation name `thunderbird-catppuccin-macchiato-${accent}`; unknown accent → `throw "common/fastmail.nix: no pinned Catppuccin Thunderbird theme for accent '${accent}'"`.
- Produces: `packages/tests/hosts-unchanged.test.sh BASE_REV` — for celebi and wailmer: PASS if `config.system.build.toplevel.drvPath` is equal at `git+file://$repo?rev=BASE_REV` and in the working tree; otherwise PASS only if this fingerprint is equal, else FAIL and print `nix run nixpkgs#nix-diff -- <old.drv> <new.drv> | head -80`:

```nix
c: let hm = c.home-manager.users.chris; sortP = ps: builtins.sort builtins.lessThan (map (p: p.outPath) ps); in {
  etc = c.system.build.etc.outPath;
  sys = sortP c.environment.systemPackages;
  files = hm.home-files.outPath;
  pkgs = sortP hm.home.packages;
  activation = builtins.mapAttrs (_: v: v.data) hm.home.activation;
}
```

- [ ] **Step 1: Write `hosts-unchanged.test.sh` and run it against the untouched tree** — `bash packages/tests/hosts-unchanged.test.sh 4c79a214705d207a7e3a83382aaf2c7f3aeb1dca` → `ok - celebi`, `ok - wailmer` (proves the harness).
- [ ] **Step 2: Write the failing accent checks** (append to `rowlett-miku.test.sh`):

```bash
dev=nixosConfigurations.rowlett.config.microvm.vms.devbox.config.config
check "celebi accent"  mauve "$(ev nixosConfigurations.celebi.config.fleet.theme.accent)"
check "wailmer accent" mauve "$(ev nixosConfigurations.wailmer.config.fleet.theme.accent)"
check "rowlett accent" teal  "$(ev nixosConfigurations.rowlett.config.fleet.theme.accent)"
check "devbox accent"  green "$(ev $dev.fleet.theme.accent)"
check "rowlett kitty tab" "#8bd5ca" "$(ev nixosConfigurations.rowlett.config.home-manager.users.chris.programs.kitty.settings.active_tab_foreground)"
check "devbox kitty tab"  "#a6da95" "$(ev $dev.home-manager.users.dev.programs.kitty.settings.active_tab_foreground)"
check "rowlett delta file-style" "bold #8bd5ca" "$(ev nixosConfigurations.rowlett.config.home-manager.users.chris.programs.delta.options.file-style)"
p10k=$(ev 'nixosConfigurations.rowlett.config.home-manager.users.chris.home.file.".p10k.zsh".text')
check "rowlett prompt teal" yes "$(grep -q '#8bd5ca' <<<"$p10k" && ! grep -q '#c6a0f6' <<<"$p10k" && echo yes)"
check "rowlett thunderbird theme" yes "$(<probe where fastmail.nix puts catppuccinTheme> | grep -q 'thunderbird-catppuccin-macchiato-teal' && echo yes)"
```
(Probe = wherever `fastmail.nix` wires `catppuccinTheme` into rowlett's config; the assertion is that rowlett's Thunderbird theme derivation is the `-teal` one.)

- [ ] **Step 3: Run** → FAILs.
- [ ] **Step 4: Implement.** `terminal.nix`: replace local `colors` with `palette`, add `accent = palette.${osConfig.fleet.theme.accent}`; `colors.mauve` → `accent` at lines 131, 164-169, 196; pass `palette` to `fetch.nix` (unchanged otherwise); `.p10k.zsh` text = `p10k.zsh` + `builtins.replaceStrings [ "#c6a0f6" ] [ accent ] (builtins.readFile ./terminal-prompt.zsh)`. `obsidian.nix`: take `osConfig`; sed pattern `.ctp-accent-${accent}`. `fastmail.nix` as in Interfaces; hosts pass `accent = osConfig.fleet.theme.accent`. Leave `common/catppuccin-macchiato-mauve.soc` and `common/fetch.nix` colours as they are.
- [ ] **Step 5: Run both tests** → `rowlett-miku.test.sh` PASS; `hosts-unchanged.test.sh 4c79a21…` → ok celebi, ok wailmer.
- [ ] **Step 6: Commit** — `git commit -m "theme: per-host Catppuccin accent (rowlett teal, devbox green)"`.

---

### Task 3: Move celebi's shared NixOS desktop bits to `common/desktop/nixos.nix`

**Files:**
- Create: `common/desktop/nixos.nix`
- Modify: `hosts/celebi/configuration.nix:111-120,325-356` (keep only freerdp, remmina, the wallpaper-for-SDDM value)

**Interfaces:**
- Produces (NixOS): `options.fleet.desktop.loginBackground : nullOr path`, default `null`. Module sets: `services.displayManager.sddm.theme = "catppuccin-macchiato-${accent}"`, `sddm.settings.Theme = { CursorTheme = "Bibata-Modern-Classic"; CursorSize = 20; }`; `environment.systemPackages` = better-blur-dx, kwin-glass, glass-style (from `customPackages pkgs`), `darkly`, `plasma-panel-colorizer`, `catppuccin-sddm.override { flavor = "macchiato"; accent; font = "Atkinson Hyperlegible Next"; fontSize = "11"; userIcon = true; } // optional { background = loginBackground; loginBackground = true; }`, `bibata-cursors`; `fonts.packages = [ atkinson-hyperlegible-next ]`; `fonts.fontconfig.defaultFonts.sansSerif = lib.mkBefore [ "Atkinson Hyperlegible Next" ]`. Needs `customPackages` from specialArgs (already passed).
- celebi sets `fleet.desktop.loginBackground = ./wallpaper.png;`.

- [ ] **Step 1: Run `hosts-unchanged.test.sh`** before editing → ok (baseline for this task).
- [ ] **Step 2: Implement** the module; celebi imports `../../common/desktop/nixos.nix` and drops the moved lines. Keep the existing comments with the moved code.
- [ ] **Step 3: Run `hosts-unchanged.test.sh 4c79a21…`** → ok celebi (drvPath or fingerprint), ok wailmer.
- [ ] **Step 4: Commit** — `git commit -m "desktop: share celebi's glass/login/font system bits"`.

---

### Task 4: Move celebi's shared Plasma pieces to `common/desktop/` (HM)

**Files:**
- Create: `common/desktop/default.nix` (HM module, options + imports), `common/desktop/theme.nix` (from `hosts/celebi/plasma.nix`: glassStyle, glassColors, catppuccin-kde + papirus packages, vicinae, workspace colours/icons/style/decoration, darklyrc, glassrc, cursor, kscreenlocker, kwin titlebar/effects/minimize, fonts, kwinrc Plugins + Effect-better-blur-dx + Effect-blurplus, plasmanotifyrc, krunner, launcher hotkey, ModifierOnlyShortcuts, glass-power), `common/desktop/panels.nix` (plain function file), `common/desktop/ui.nix` (`{ font = "Atkinson Hyperlegible Next"; }`)
- Move (git mv): `hosts/celebi/{system-menu,tailnet-menu,obsidian-launcher,remmina}.nix` → `common/desktop/`
- Modify: `hosts/celebi/plasma.nix` (keeps: `desktops`, celebi panels via helpers, `virtualDesktops.names`, Ctrl+N + Meta+Left/Right kwin shortcuts, Remmina window rules, celebi option values)

**Interfaces:**
- Produces (HM options, all under `fleet.desktop`):
  - `wallpaper : str` (no default) → `programs.plasma.workspace.wallpaper` and `kscreenlocker.appearance.wallpaper`. Hosts stop passing `wallpaper` to `common/plasma.nix`.
  - `launcherKeys : listOf str` (no default) → `hotkeys.commands.launcher.keys` and `shortcuts."services/plasma-manager-commands.desktop".launcher`.
  - `glass.batteryProfiles : bool` default `false` → when true, the `glass-power` script + `powerdevilrc` RunScript entries exactly as celebi has them.
  - `systemMenu.extraEntries : listOf (nullOr (submodule { text : str; icon : str; cmd : str; }))` default `[ ]`, appended after "Shut Down…" (null = separator).
  - `tailnetMenu.remotes : listOf attrs` (no default; same shape as celebi's list: `name host profile port desktop icon tailnet`).
  - `tailnetMenu.controls : bool` default `true` → when false, omit the on/off `Switch`, the exit-node section and "Exit nodes & settings…". With `true`, generated `main.qml` must be byte-identical to today's.
- Accent in `theme.nix`: `Accent = capitalised accent`; colour scheme file `CatppuccinMacchiato${Accent}Glass.colors` built from `${catppuccinKde}/share/color-schemes/CatppuccinMacchiato${Accent}.colors`, `Name=Catppuccin Macchiato ${Accent} (glass title bars)`; `catppuccin-kde.override { flavour = [ "macchiato" ]; accents = [ accent ]; }`; `catppuccin-papirus-folders.override { flavor = "macchiato"; accent; }`; vicinae theme id `catppuccin-macchiato-${accent}`, `colors.core.accent = <uppercase hex of accent>` (celebi today: `#C6A0F6`). Keep the Plasma style id/name `celebi-glass` / "Breeze Glass (celebi)" (renaming changes celebi; out of scope).
- Produces (`panels.nix`): `import ../../common/desktop/panels.nix { inherit lib; }` →
  - `glass { alpha, radius ? 0, borderSides ? null, shadow ? false }` (celebi's Panel Colorizer widget, verbatim)
  - `dockEdge` (verbatim)
  - `topBar { pager ? false, trayHidden, trayExtra, screen ? null }` → celebi's top panel attrset (pager widget + its spacer only when `pager`), `screen` set only when non-null
  - `dock { launchers, screen ? null }` → celebi's dock attrset

- [ ] **Step 1: Write failing checks** (append):

```bash
cel=nixosConfigurations.celebi.config.home-manager.users.chris
check "celebi tailnet controls default" true "$(ev $cel.fleet.desktop.tailnetMenu.controls)"
check "celebi launcher keys" '["Meta","Meta+Space"]' "$(evj $cel.fleet.desktop.launcherKeys)"
```
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** the move. celebi's `plasma.nix` imports `../../common/desktop` and `(import ./app-themes.nix …)`/`discord.nix` stay celebi-local until Task 5; sets `fleet.desktop = { wallpaper = "${./wallpaper.png}"; launcherKeys = [ "Meta" "Meta+Space" ]; glass.batteryProfiles = true; tailnetMenu.remotes = <today's three>; }`.
- [ ] **Step 4: Run** → `rowlett-miku.test.sh` PASS; `hosts-unchanged.test.sh 4c79a21…` ok celebi, ok wailmer. If celebi fails, read the nix-diff and fix ordering/text until the fingerprint matches.
- [ ] **Step 5: Commit** — `git commit -m "desktop: move celebi's Plasma theme, menus and panels into common/desktop"`.

---

### Task 5: Accent-aware app themes and Discord in `common/desktop/`

**Files:**
- Move (git mv): `hosts/celebi/app-themes.nix`, `hosts/celebi/discord.nix`, `hosts/celebi/themes/*` → `common/desktop/` (`themes/` beside them)
- Create: `common/desktop/themes/element-catppuccin-macchiato-teal.json` (`curl -fsS https://element.catppuccin.com/macchiato/teal.json -o …`), `common/desktop/themes/telegram-catppuccin-macchiato-teal.tdesktop-palette` (copy of the mauve file with line 43 `ctpAccent: ctpTeal;` and header lines 1-3 saying teal; `grep -q '^ctpTeal:'` the file first)
- Modify: `hosts/celebi/home.nix` / `plasma.nix` import paths

**Interfaces:**
- Consumes: `osConfig.fleet.theme.accent`.
- Produces: Firefox xpi table `{ mauve = "sha256-9a9i7Wvwwn1BL2gyVTXjn95O0IxFtf2dkob6++27nkc="; teal = "sha256-5s6pIZHWqUximyZUte/EKvJA2b+FeCmCe8vq5lqEC6s="; }` (URL `…/releases/download/old/catppuccin_macchiato_${accent}.xpi`); Element JSON `./themes/element-catppuccin-macchiato-${accent}.json` with celebi's contrast overrides applied on top; Telegram `./themes/telegram-catppuccin-macchiato-${accent}.tdesktop-palette`; Vencord theme file `catppuccin-macchiato-${accent}.theme.css`, `@name Catppuccin Macchiato (${Accent})`, import URL `https://catppuccin.github.io/discord/dist/catppuccin-macchiato-${accent}.theme.css` (teal URL verified 200). Missing table entry or vendored file → `throw "common/desktop/app-themes.nix: no pinned <asset> for accent '<accent>'"`.

- [ ] **Step 1: Write a failing check** that an unpinned accent fails clearly (Review Focus 1), by evaluating rowlett with the accent forced to one that has no pinned assets:
```bash
msg=$(nix eval --impure --raw --expr 'let f = builtins.getFlake "path:'"$repo"'"; c = f.nixosConfigurations.rowlett.extendModules { modules = [ { fleet.theme.accent = "sky"; } ]; }; in c.config.home-manager.users.chris.programs.firefox.policies.ExtensionSettings."{998d0435-a079-4dcc-ad24-7333b3463bca}".install_url' 2>&1 || true)
check "unpinned accent names itself" yes "$(grep -q "accent 'sky'" <<<"$msg" && echo yes)"
```
(`fleet.theme.accent` set twice conflicts; use `lib.mkForce "sky"` in that module.)
- [ ] **Step 2: Run** → FAIL (module still celebi-local / mauve-only).
- [ ] **Step 3: Implement** the move + accent tables + vendored teal files.
- [ ] **Step 4: Run** → PASS; `hosts-unchanged.test.sh` ok celebi (moved files keep their names, so store paths match), ok wailmer.
- [ ] **Step 5: Commit** — `git commit -m "desktop: accent-aware Firefox, Element, Telegram, Discord themes (+ teal)"`.

---

### Task 6: rowlett Plasma desktop

**Files:**
- Create: `hosts/rowlett/plasma.nix`
- Modify: `hosts/rowlett/home.nix` (imports: `./plasma.nix`, `../../common/desktop`, app-themes, discord; drop the `common/plasma.nix` call there; remove `spotify`, `element-desktop`, `firefox` from stable-pkgs, `discord` from unstable-pkgs, and `home.file.".config/discord/settings.json"`; add `osConfig` arg)
- Modify: `hosts/rowlett/configuration.nix` (import `../../common/desktop/nixos.nix`; accent already teal)
- Modify: `flake.nix` rowlett home-manager block: `extraSpecialArgs` gains `spicePkgs = inputs.spicetify-nix.legacyPackages.${system};` and `vencord-latest = inputs.nixpkgs-latest.legacyPackages.${system}.vencord;`; `sharedModules` gains `inputs.spicetify-nix.homeManagerModules.spicetify`.

**Interfaces:**
- Consumes: `fleet.desktop.*` (Task 4), `panels.nix` helpers, `common/plasma.nix` args `{ panels, virtualDesktops, keyboardOptions, extraFavorites, launchers = [ ]; }`.
- rowlett values: `fleet.desktop.wallpaper = "/home/chris/Pictures/Wallpapers/center.jpg"`; `launcherKeys = [ "Ctrl+Space" ]`; `glass.batteryProfiles = false`; `tailnetMenu.controls = false`; `tailnetMenu.remotes` = celebi's devbox + mac-studio entries with `desktop = 0`; `virtualDesktops = 1`; `keyboardOptions = [ "ctrl:swap_lwin_lctl" ]`; `extraFavorites = [ "chatgpt" "com.anthropic.Claude" ]`.
- Panels: `topBar { screen = 0; trayHidden = [ "dev.deedles.Trayscale" "remmina-icon" ]; trayExtra = <celebi's list minus "org.kde.plasma.battery" and "org.kde.plasma.brightness"> ++ [ "org.kde.plasma.nightcolorcontrol" ]; }` and `dock { screen = 0; launchers = [ "preferred://browser" "preferred://filemanager" "file:///etc/profiles/per-user/chris/share/applications/kitty.desktop" …code, spotify, discord, element-desktop, org.telegram.desktop, slack (rowlett's current list) ]; }`. Screen 0 = DP-2 (primary; verified).

- [ ] **Step 1: Write failing checks** (append; Review Focus 5):

```bash
row=nixosConfigurations.rowlett.config.home-manager.users.chris
check "rowlett colour scheme" CatppuccinMacchiatoTealGlass "$(ev $row.programs.plasma.workspace.colorScheme)"
check "rowlett sddm theme" catppuccin-macchiato-teal "$(ev nixosConfigurations.rowlett.config.services.displayManager.sddm.theme)"
check "rowlett launcher keys" '["Ctrl+Space"]' "$(evj $row.fleet.desktop.launcherKeys)"
check "rowlett no Meta tap" '""' "$(evj $row.programs.plasma.configFile.kwinrc.ModifierOnlyShortcuts.Meta.value)"
check "rowlett one desktop" 1 "$(ev $row.programs.plasma.kwin.virtualDesktops.number)"
check "rowlett panels on screen 0" '[0,0]' "$(evj $row.programs.plasma.panels --apply 'ps: map (p: p.screen) ps')"
check "rowlett tailnet controls" false "$(ev $row.fleet.desktop.tailnetMenu.controls)"
check "rowlett remotes" '["devbox","mac-studio"]' "$(evj $row.fleet.desktop.tailnetMenu.remotes --apply 'rs: map (r: r.name) rs')"
check "rowlett wallpaper" /home/chris/Pictures/Wallpapers/center.jpg "$(ev $row.programs.plasma.kscreenlocker.appearance.wallpaper)"
check "rowlett vicinae accent" '#8BD5CA' "$(ev $row.programs.vicinae.themes.catppuccin-macchiato-teal.colors.core.accent)"
```
(If plasma-manager stores `configFile` values as plain strings, drop `.value`.)
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** → PASS; `nix build --no-link .#nixosConfigurations.rowlett.config.system.build.toplevel` succeeds; `hosts-unchanged.test.sh` ok celebi, ok wailmer.
- [ ] **Step 5: Commit** — `git commit -m "rowlett: celebi's glass desktop in Catppuccin teal"`.
- [ ] **Step 6 (Chris, live check):** ask about devbox restart (accent change from Task 2 is in this switch), `nixr`, log out/in. Check: top bar + dock on the 1440p screen only; teal accent; `center.jpg` on both screens and lock screen (`loginctl lock-session`); Ctrl+Space (physical Win+Space) opens vicinae; a lone left-Ctrl tap does nothing; glass effects load; `fastfetch` still shows Rowlet; prompt/kitty tabs teal. One-time: Catppuccin theme in Firefox add-ons, Teal in Spotify theme settings, Telegram palette via Settings → Chat Settings → Choose from file (`~/.local/share/themes/telegram/`).

---

### Task 7: Restart to Windows (local only)

**Files:**
- Create: `hosts/rowlett/windows-boot/find-entry.sh` — prints the 4-hex-digit BootNum of the entry labelled exactly `Windows Boot Manager` from `efibootmgr` output (PATH); match `^Boot([0-9A-Fa-f]{4})\*? Windows Boot Manager(\t| *$|[[:space:]]+[A-Z]+\()` per line; 0 matches → stderr `no "Windows Boot Manager" firmware entry`, exit 1; >1 → stderr `ambiguous: several "Windows Boot Manager" entries: <nums>`, exit 1.
- Create: `hosts/rowlett/windows-boot/default.nix` — NixOS module: `reboot-to-windows.service` (oneshot: `efibootmgr --bootnext "$(find-entry)"` then `systemctl reboot`; `set -euo pipefail` so a lookup failure never reboots), polkit rule, `restart-to-windows` user command, desktop entry.
- Create: `packages/tests/windows-boot-entry.test.sh`
- Modify: `hosts/rowlett/configuration.nix` (import), `hosts/rowlett/plasma.nix` (`fleet.desktop.systemMenu.extraEntries`)

**Interfaces:**
- Produces: command `restart-to-windows` (in `environment.systemPackages`): `kdialog --title "Restart to Windows" --warningcontinuecancel "Restart rowlett into Windows now?\n\ndevbox stops too, and both stay offline until rowlett boots NixOS again." --continue-label "Restart"`; on continue → `systemctl start reboot-to-windows.service`; cancel → exit 0, nothing else.
- Polkit (`security.polkit.extraConfig`):
```js
polkit.addRule(function (action, subject) {
  if (action.id == "org.freedesktop.systemd1.manage-units" &&
      action.lookup("unit") == "reboot-to-windows.service" &&
      action.lookup("verb") == "start" && subject.user == "chris") {
    return (subject.local && subject.active) ? polkit.Result.YES : polkit.Result.NO;
  }
});
```
- Desktop entry: Name "Windows", Comment "Restart into Windows", Icon `windows` (Papirus; fall back to `distributor-logo-windows` if absent), Exec `restart-to-windows`, `OnlyShowIn=KDE;`.
- Menu entry: `{ text = "Restart to Windows…"; icon = <same icon>; cmd = "restart-to-windows"; }`.

- [ ] **Step 1: Write failing tests** (`windows-boot-entry.test.sh`, fake `efibootmgr` on PATH printing a fixture). Cases → expected:
  - rowlett's real output (Boot0000 Rowlett, Boot0001* Windows Boot Manager\tHD(…), Boot0002* Linux Boot Manager, Boot0006* UEFI OS) → `0001`, exit 0
  - inactive `Boot0003 Windows Boot Manager` (no `*`) only → `0003`
  - no Windows entry → exit 1, stderr contains `no "Windows Boot Manager"`
  - two Windows entries (0001, 0004) → exit 1, stderr contains `ambiguous`
  - only `Boot0005* Windows Boot Manager (old)` → exit 1 (exact label)
  Append to `rowlett-miku.test.sh` (Review Focus 2):
```bash
pk=$(ev nixosConfigurations.rowlett.config.security.polkit.extraConfig)
check "polkit local-only" yes "$(grep -q 'reboot-to-windows.service' <<<"$pk" && grep -q 'subject.local && subject.active' <<<"$pk" && echo yes)"
check "windows service exists" oneshot "$(ev nixosConfigurations.rowlett.config.systemd.services.reboot-to-windows.serviceConfig.Type)"
```
- [ ] **Step 2: Run** both → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** → PASS; rowlett toplevel builds; `hosts-unchanged.test.sh` ok.
- [ ] **Step 5: Commit** — `git commit -m "rowlett: Restart to Windows (local session only)"`.
- [ ] **Step 6 (Chris, live check):** `nixr`. Over SSH from another machine: `pkcheck --action-id org.freedesktop.systemd1.manage-units --process $$ --detail unit reboot-to-windows.service --detail verb start` → "Not authorized" with no prompt. In Plasma: snowflake → "Restart to Windows…" → Cancel does nothing; Continue boots Windows once; the next reboot lands in NixOS. The launcher shows "Windows"; rowlett's XFCE whisker menu doesn't. Then ask Chris whether to delete `~/bootwindows.sh` and `~/windowsboot.sh`. Mention: firmware entry Boot0000 "Rowlett" is a stale Arch entry (out of scope).

---

### Task 8: Shared XFCE module (devbox green, rowlett xrdp teal)

**Files:**
- Create: `common/xfce/default.nix` (options, xfconf, panels, launchers), `common/xfce/theme.nix` (GTK/xfwm4 theme build, moved from `common/devbox/desktop.nix:3-38`)
- Delete: `common/devbox/xfce-panel.nix`, `hosts/rowlett/xfce-panel.nix`
- Modify: `common/devbox/desktop.nix` (keep screensaver/power/session/helpers.rc; theme + gtk + pointerCursor move out), `common/devbox/home.nix` (import `../xfce`, set options), `hosts/rowlett/home.nix` (import `../../common/xfce`, set options)

**Interfaces:**
- Produces (HM options under `fleet.xfce`): `launchers : listOf (submodule { name : str; exec : str; icon : str; })`; `label : str` default `osConfig.networking.hostName`; `manageGtk : bool` default `false` (true → `gtk.*` + `home.pointerCursor` as devbox has today, with the accent theme).
- Theme: base `catppuccin-gtk.override { variant = "macchiato"; accents = [ accent ]; }` + the existing xfwm4 asset render (dir `catppuccin-macchiato-${accent}-standard`); derived theme `catppuccin-macchiato-${accent}-xfce` = copy of that theme with appended to `gtk-3.0/gtk.css`:
```css
#panel-1 { border-bottom: 2px solid <accentHex>; }
#whiskermenu-button label { color: <accentHex>; font-weight: bold; }
```
  (xfce4-panel 4.20 names panel windows `panel-<id>`; whiskermenu's button is `#whiskermenu-button` — both verified in the binaries.) xsettings `Net/ThemeName` and xfwm4 `general/theme` = the derived name.
- xfconf (both hosts): xsettings as devbox today (`Net/IconThemeName` Papirus-Dark, fonts Atkinson Hyperlegible Next 11 / JetBrainsMono Nerd Font 11, Bibata 24); xfwm4 `general/use_compositing = false`, `general/title_font`, `general/button_layout = "O|HMC"`.
- Panels (`xfce4-panel.xml`, `force = true`): panel-1 top `p=6;x=0;y=0`, size 30, full length, `dark-mode` true: plugin-1 whiskermenu (`button-icon = "nix-snowflake-white"`, `show-button-title = true`, `button-title = label`), plugin-2 separator (`expand = true`, `style = 0`), plugin-3 systray, plugin-4 clock (`%a %b %-d  %H:%M`, layout 3). panel-2 bottom `p=8;x=0;y=0`, size 36, always visible: plugins 10.. launchers (`launcher-<id>/<name>.desktop` files, as today), then separator, then tasklist (grouping 1, show-labels true).
- devbox: `manageGtk = true`; launchers kitty, firefox, zed (`zeditor`), thunar, chromium, System Monitor (`xfce4-taskmanager`), Screenshot (`xfce4-screenshooter`) with today's icons. rowlett: `manageGtk = false`; launchers Firefox, Files (thunar), Kitty.

- [ ] **Step 1: Write failing checks** (append; Review Focus 4):
```bash
check "rowlett xfce theme"  catppuccin-macchiato-teal-xfce  "$(ev "$row.xfconf.settings.xsettings.\"Net/ThemeName\"")"
check "devbox xfce theme"   catppuccin-macchiato-green-xfce "$(ev "$dev.home-manager.users.dev.xfconf.settings.xsettings.\"Net/ThemeName\"")"
check "rowlett no gtk.*"    false "$(ev $row.gtk.enable)"
check "rowlett no pointerCursor" true "$(evj $row.home.pointerCursor --apply 'x: x == null')"
check "rowlett compositing off" false "$(ev "$row.xfconf.settings.xfwm4.\"general/use_compositing\"")"
check "devbox label" devbox "$(ev $dev.home-manager.users.dev.fleet.xfce.label)"
check "rowlett panel css" yes "$(f=$(nix build --no-link --print-out-paths "$repo#nixosConfigurations.rowlett.config.home-manager.users.chris.fleet.xfce.themePackage"); grep -q '#panel-1 { border-bottom: 2px solid #8bd5ca; }' $f/share/themes/catppuccin-macchiato-teal-xfce/gtk-3.0/gtk.css && echo yes)"
```
(Expose the derived theme as read-only option `fleet.xfce.themePackage` for this check and for xsettings.)
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement**; delete the two old panel files.
- [ ] **Step 4: Run** → PASS; `nix build --no-link .#nixosConfigurations.rowlett.config.system.build.toplevel` (includes devbox) succeeds; `hosts-unchanged.test.sh` ok celebi, ok wailmer.
- [ ] **Step 5: Commit** — `git commit -m "xfce: one shared themed setup; devbox green, rowlett xrdp teal"`.
- [ ] **Step 6 (Chris, live check):** ask about devbox restart, `nixr`, `devvm-up` if it was down. From celebi: Remmina into rowlett → teal XFCE, top panel "❄ rowlett" in teal with a teal line, dock below, no Windows entry in the whisker menu; into devbox → green with "❄ devbox". In rowlett's Plasma, a GTK app (e.g. `gnome-calculator` if present, or Firefox's file dialog) still looks Breeze-on-Catppuccin.
- [ ] **Step 7: Plain background.** In each live XFCE session run `xfconf-query -c xfce4-desktop -l | grep -E 'color-style|image-style'` to get the backdrop property paths (they include the RDP monitor name). Add to `common/xfce/default.nix` xfconf `xfce4-desktop` for those paths: `image-style = 0`, `color-style = 0`, `rgba1 = [ 0.141 0.153 0.227 1.0 ]` (`#24273a`; xfconf type double array). Re-run tests, commit `xfce: plain Catppuccin base backdrop`, Chris re-checks on next RDP login.

---

## Self-review notes

- Spec coverage: accent (T2, T4–T5), rowlett Plasma incl. wallpaper/lock/SDDM/keyboard/tailnet/cleanups (T3, T6), Restart to Windows local-only (T7), XFCE identity + flat + shared (T8), LBP2 seeded (T1), celebi/wailmer unchanged (every task), audio untouched (Global Constraints), fetch unchanged (T2).
- Names used across tasks: `fleet.theme.accent`, `fleet.desktop.{wallpaper,launcherKeys,glass.batteryProfiles,systemMenu.extraEntries,tailnetMenu.remotes,tailnetMenu.controls,loginBackground}`, `fleet.xfce.{launchers,label,manageGtk,themePackage}`, `restart-to-windows`, `reboot-to-windows.service`, `packages/tests/{rowlett-miku,hosts-unchanged,windows-boot-entry}.test.sh`.
