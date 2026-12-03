#!/usr/bin/env bash
# Evaluation checks for the rowlett Miku desktop work
# (docs/superpowers/specs/2026-12-02-rowlett-miku-desktop-design.md).
# Run: bash packages/tests/rowlett-miku.test.sh
set -u
unset LD_LIBRARY_PATH

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
fails=0

check() { # check <description> <expected> <actual>
  if [ "$2" = "$3" ]; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected: $2"
    echo "       actual:   $3"
    fails=$((fails + 1))
  fi
}

# ev <attr path> [nix eval args...] — raw value, or "ERR: <last error line>".
_eval() { # _eval <raw|json> <attr path> [nix eval args...]
  local out err
  err=$(mktemp)
  # stderr kept apart: a dirty tree prints a warning on every eval.
  out=$(nix eval "--$1" "$repo#$2" "${@:3}" 2>"$err") || out="ERR: $(grep -m1 'error:' "$err" || tail -1 "$err")"
  rm -f "$err"
  printf '%s' "$out"
}
ev() { _eval raw "$@"; }
# evj <attr path> [nix eval args...] — JSON value.
evj() { _eval json "$@"; }

cel=nixosConfigurations.celebi.config.home-manager.users.chris
row=nixosConfigurations.rowlett.config.home-manager.users.chris

# --- LBP2 -----------------------------------------------------------------
check "lbp2 iso on rowlett is celebi's" \
  "$(ev $cel.programs.ps3.games.lbp2.disc.iso.outPath)" \
  "$(ev $row.programs.ps3.games.lbp2.disc.iso.outPath)"
check "ps3 enabled on rowlett" true "$(ev $row.programs.ps3.enable --apply builtins.toJSON)"

# --- Per-host accent --------------------------------------------------------
dev=nixosConfigurations.rowlett.config.microvm.vms.devbox.config.config
check "celebi accent" mauve "$(ev nixosConfigurations.celebi.config.fleet.theme.accent)"
check "wailmer accent" mauve "$(ev nixosConfigurations.wailmer.config.fleet.theme.accent)"
check "rowlett accent" teal "$(ev nixosConfigurations.rowlett.config.fleet.theme.accent)"
check "devbox accent" green "$(ev $dev.fleet.theme.accent)"
check "rowlett kitty tab" "#8bd5ca" "$(ev $row.programs.kitty.settings.active_tab_foreground)"
check "devbox kitty tab" "#a6da95" "$(ev $dev.home-manager.users.dev.programs.kitty.settings.active_tab_foreground)"
check "celebi kitty tab" "#c6a0f6" "$(ev $cel.programs.kitty.settings.active_tab_foreground)"
check "rowlett fzf prompt" "#8bd5ca" "$(ev $row.programs.fzf.colors.prompt)"
check "rowlett delta file-style" "bold #8bd5ca" "$(ev $row.programs.delta.options.file-style)"
p10k=$(ev "$row.home.file.\".p10k.zsh\".text")
check "rowlett prompt is teal, not mauve" yes \
  "$(grep -q '#8bd5ca' <<<"$p10k" && ! grep -q '#c6a0f6' <<<"$p10k" && echo yes)"
check "rowlett thunderbird theme" yes \
  "$(evj $row.programs.thunderbird.profiles --apply 'ps: builtins.concatMap (p: map (e: e.name) p.extensions) (builtins.attrValues ps)' \
    | grep -q 'thunderbird-catppuccin-macchiato-teal' && echo yes)"
# built: the accent lives in the theme's sed script output.
obsDrv=$(ev $row.programs.obsidian.vaults.ObsidianVault.settings.themes --apply 'ts: (builtins.head ts).pkg.drvPath')
obsOut=$(nix build --no-link --print-out-paths "$obsDrv^out" 2>/dev/null)
check "rowlett obsidian default accent is teal" yes \
  "$(grep -q '^\.ctp-accent-teal,$' "$obsOut/theme.css" 2>/dev/null && echo yes)"

# --- Shared desktop, system side ---------------------------------------------
check "celebi login background is its wallpaper" yes \
  "$(ev nixosConfigurations.celebi.config.fleet.desktop.loginBackground --apply 'p: if p == null then "null" else baseNameOf p' | grep -q 'wallpaper.png' && echo yes)"
check "celebi sddm theme" catppuccin-macchiato-mauve "$(ev nixosConfigurations.celebi.config.services.displayManager.sddm.theme)"

# --- Shared desktop, home-manager side ----------------------------------------
check "celebi tailnet controls default" true "$(ev $cel.fleet.desktop.tailnetMenu.controls --apply builtins.toJSON)"
check "celebi launcher keys" '["Meta","Meta+Space"]' "$(evj $cel.fleet.desktop.launcherKeys)"
check "celebi battery glass" true "$(ev $cel.fleet.desktop.glass.batteryProfiles --apply builtins.toJSON)"
check "celebi system menu has no extras" '[]' "$(evj $cel.fleet.desktop.systemMenu.extraEntries)"

# What a host setting these would get: celebi with one module added.
ext() { # ext <host> <module> <expr over that host's home config `h`>
  ev "nixosConfigurations.$1" --apply "c: let h = (c.extendModules { modules = [ ($2) ]; }).config.home-manager.users.chris; in $3"
}
qml() { echo "h.xdg.dataFile.\"plasma/plasmoids/xyz.chrismiller.$1\".source.mainQml"; }
noControls=$(ext celebi '{ home-manager.users.chris.fleet.desktop.tailnetMenu.controls = false; }' "$(qml tailnet)")
check "tailnet controls off: no switch, exit nodes or Trayscale" yes \
  "$(grep -q 'Remote desktops' <<<"$noControls" && ! grep -q 'Switch\|Exit node\|trayscale' <<<"$noControls" && echo yes)"
extraMenu=$(ext celebi '{ home-manager.users.chris.fleet.desktop.systemMenu.extraEntries = [ null { text = "Windows"; icon = "w"; cmd = "c"; } ]; }' "$(qml systemmenu)")
check "system menu extras follow Shut Down" yes \
  "$(grep -qF '"text":"Shut Down…"},null,{"cmd":"c","icon":"w","text":"Windows"}]' <<<"$extraMenu" && echo yes)"

# --- App themes follow the accent (celebi forced to another accent) -----------
asAccent() { echo "({ lib, ... }: { fleet.theme.accent = lib.mkForce \"$1\"; })"; }
ff=$(ext celebi "$(asAccent teal)" 'builtins.toJSON h.programs.firefox.policies.ExtensionSettings')
check "firefox theme follows the accent" yes \
  "$(grep -qF '{"{658bd4ed-c245-454a-8fd6-fd9de5e1b046}":' <<<"$ff" && grep -qF 'catppuccin_macchiato_teal.xpi' <<<"$ff" && echo yes)"
check "element theme follows the accent" "custom-Catppuccin Macchiato (Teal)" \
  "$(ext celebi "$(asAccent teal)" 'h.programs.element-desktop.settings.default_theme')"
check "telegram palette follows the accent" true \
  "$(ext celebi "$(asAccent teal)" 'builtins.toJSON (h.xdg.dataFile ? "themes/telegram/catppuccin-macchiato-teal.tdesktop-palette")')"
check "vencord theme follows the accent" true \
  "$(ext celebi "$(asAccent teal)" 'builtins.toJSON (h.xdg.configFile ? "Vencord/themes/catppuccin-macchiato-teal.theme.css")')"
# Review Focus 1: an accent with no pinned assets fails naming itself.
unpinned=$(nix eval --raw "$repo#nixosConfigurations.celebi" --apply "c: let h = (c.extendModules { modules = [ ($(asAccent sky)) ]; }).config.home-manager.users.chris; in builtins.toJSON h.programs.firefox.policies.ExtensionSettings" 2>&1 || true)
check "unpinned accent names itself" yes "$(grep -q "no pinned .* for accent 'sky'" <<<"$unpinned" && echo yes)"

# --- rowlett's Plasma desktop ---------------------------------------------------
check "rowlett colour scheme" CatppuccinMacchiatoTealGlass "$(ev $row.programs.plasma.workspace.colorScheme)"
check "rowlett sddm theme" catppuccin-macchiato-teal "$(ev nixosConfigurations.rowlett.config.services.displayManager.sddm.theme)"
check "rowlett login keeps the plain background" null "$(evj nixosConfigurations.rowlett.config.fleet.desktop.loginBackground)"
check "rowlett launcher keys" '["Ctrl+Space"]' "$(evj $row.fleet.desktop.launcherKeys)"
check "rowlett no Meta tap" '""' "$(evj $row.programs.plasma.configFile.kwinrc.ModifierOnlyShortcuts.Meta.value)"
check "rowlett one desktop" 1 "$(evj $row.programs.plasma.kwin.virtualDesktops.number)"
check "rowlett panels on screen 0" '[0,0]' "$(evj $row.programs.plasma.panels --apply 'ps: map (p: p.screen) ps')"
check "rowlett no pager" false "$(evj $row.programs.plasma.panels --apply 'ps: builtins.any (w: builtins.isAttrs w && w ? pager) (builtins.head ps).widgets')"
check "rowlett tailnet controls" false "$(evj $row.fleet.desktop.tailnetMenu.controls)"
check "rowlett remotes" '["devbox","mac-studio"]' "$(evj $row.fleet.desktop.tailnetMenu.remotes --apply 'rs: map (r: r.name) rs')"
check "rowlett remotes stay on the desktop" '[0,0]' "$(evj $row.fleet.desktop.tailnetMenu.remotes --apply 'rs: map (r: r.desktop) rs')"
check "rowlett wallpaper" /home/chris/Pictures/Wallpapers/center.jpg "$(ev $row.programs.plasma.workspace.wallpaper)"
check "rowlett lock screen wallpaper" /home/chris/Pictures/Wallpapers/center.jpg "$(ev $row.programs.plasma.kscreenlocker.appearance.wallpaper)"
check "rowlett vicinae accent" '#8BD5CA' "$(ev $row.programs.vicinae.themes.catppuccin-macchiato-teal.colors.core.accent)"
check "rowlett no battery glass" false "$(evj $row.programs.plasma.configFile.powerdevilrc --apply 'p: p ? "AC/RunScript"')"
check "rowlett firefox theme is teal" true "$(evj $row.programs.firefox.policies.ExtensionSettings --apply 's: s ? "{658bd4ed-c245-454a-8fd6-fd9de5e1b046}"')"
check "rowlett element theme is teal" "custom-Catppuccin Macchiato (Teal)" "$(ev $row.programs.element-desktop.settings.default_theme)"
check "rowlett no stray discord settings" false "$(evj $row.home.file --apply 'f: f ? ".config/discord/settings.json"')"

# --- Restart to Windows (local session only) -----------------------------------
rsys=nixosConfigurations.rowlett.config
pk=$(ev $rsys.security.polkit.extraConfig)
check "polkit: only the local active session may start it" yes \
  "$(grep -q '"reboot-to-windows.service"' <<<"$pk" && grep -q 'subject.local && subject.active' <<<"$pk" && grep -q 'polkit.Result.NO' <<<"$pk" && echo yes)"
check "windows service is a oneshot" oneshot "$(ev $rsys.systemd.services.reboot-to-windows.serviceConfig.Type)"
check "windows service isn't started at boot" '[]' "$(evj $rsys.systemd.services.reboot-to-windows.wantedBy)"
check "system menu offers Restart to Windows" '[null,{"cmd":"restart-to-windows","icon":"distributor-logo-windows","text":"Restart to Windows…"}]' \
  "$(evj $row.fleet.desktop.systemMenu.extraEntries)"
check "celebi has no Windows service" false "$(evj nixosConfigurations.celebi.config.systemd.services --apply 's: s ? reboot-to-windows')"

# --- XFCE: rowlett's xrdp session and devbox's desktop --------------------------
dh=$dev.home-manager.users.dev
check "rowlett xfce theme" catppuccin-macchiato-teal-xfce "$(ev "$row.xfconf.settings.xsettings.\"Net/ThemeName\"")"
check "devbox xfce theme" catppuccin-macchiato-green-xfce "$(ev "$dh.xfconf.settings.xsettings.\"Net/ThemeName\"")"
check "rowlett xfwm4 theme" catppuccin-macchiato-teal-xfce "$(ev "$row.xfconf.settings.xfwm4.\"general/theme\"")"
check "rowlett leaves GTK to Plasma" false "$(evj $row.gtk.enable)"
check "rowlett no pointerCursor" true "$(evj $row.home.pointerCursor --apply 'x: x == null')"
check "devbox keeps managing GTK" catppuccin-macchiato-green-xfce "$(ev $dh.gtk.theme.name)"
check "rowlett compositing off" false "$(evj "$row.xfconf.settings.xfwm4.\"general/use_compositing\"")"
check "devbox label" devbox "$(ev $dh.fleet.xfce.label)"
check "rowlett label" rowlett "$(ev $row.fleet.xfce.label)"
panelXml() { ev "$1.xdg.configFile.\"xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml\".text"; }
rp=$(panelXml $row)
check "rowlett whisker button says rowlett" yes \
  "$(grep -q '<property name="button-title" type="string" value="rowlett"/>' <<<"$rp" && grep -q 'value="nix-snowflake-white"' <<<"$rp" && echo yes)"
check "rowlett panels: top bar and dock" yes \
  "$(grep -q 'value="p=6;x=0;y=0"' <<<"$rp" && grep -q 'value="p=8;x=0;y=0"' <<<"$rp" && echo yes)"
check "devbox whisker button says devbox" yes \
  "$(panelXml $dh | grep -q '<property name="button-title" type="string" value="devbox"/>' && echo yes)"
check "devbox launchers" '["chromium.desktop","firefox.desktop","kitty.desktop","thunar.desktop","xfce4-screenshooter.desktop","xfce4-taskmanager.desktop","zeditor.desktop"]' \
  "$(evj $dh.xdg.configFile --apply 'f: builtins.sort builtins.lessThan (map baseNameOf (builtins.filter (n: builtins.match "xfce4/panel/launcher-.*" n != null) (builtins.attrNames f)))')"
themeOut=$(nix build --no-link --print-out-paths "$repo#$row.fleet.xfce.themePackage" 2>/dev/null)
css=$themeOut/share/themes/catppuccin-macchiato-teal-xfce/gtk-3.0
check "rowlett panel accent line (light and dark css)" yes \
  "$(grep -qF '#panel-1 { border-bottom: 2px solid #8bd5ca; }' "$css/gtk.css" 2>/dev/null && grep -qF '#panel-1 { border-bottom: 2px solid #8bd5ca; }' "$css/gtk-dark.css" 2>/dev/null && echo yes)"
check "rowlett whisker label in teal" yes \
  "$(grep -qF '#whiskermenu-button label { color: #8bd5ca; font-weight: bold; }' "$css/gtk-dark.css" 2>/dev/null && echo yes)"
check "rowlett xfwm4 title bars rendered" yes \
  "$(ls "$themeOut/share/themes/catppuccin-macchiato-teal-xfce/xfwm4/"*.png >/dev/null 2>&1 && echo yes)"

# --- Final review fixes -----------------------------------------------------------
# xfsettingsd copies XFCE's GTK theme into dconf, which Plasma's (Wayland) GTK
# apps read: rowlett pins it to Breeze there.
check "rowlett dconf pins Plasma's GTK theme to Breeze" true \
  "$(evj $rsys.programs.dconf.profiles.user.databases --apply 'ds: builtins.any (d: ((d.settings."org/gnome/desktop/interface".gtk-theme or null) == "Breeze") && builtins.elem "/org/gnome/desktop/interface/gtk-theme" d.locks) ds')"
# vicinae launches get their own app-<name>@ unit, so the Firefox cap applies.
check "rowlett vicinae launches through app-unit" yes \
  "$(ev $row.programs.vicinae.settings.providers.applications.preferences.launchPrefix | grep -q '/bin/app-unit$' && echo yes)"
check "celebi vicinae launch prefix untouched" false \
  "$(evj $cel.programs.vicinae.settings --apply 's: s ? providers')"
# Cursor size: rowlett keeps its 24, celebi its 20.
check "rowlett plasma cursor 24" 24 "$(evj $row.programs.plasma.workspace.cursor.size)"
check "rowlett login cursor 24" 24 "$(evj $rsys.services.displayManager.sddm.settings.Theme.CursorSize)"
check "celebi plasma cursor 20" 20 "$(evj $cel.programs.plasma.workspace.cursor.size)"

[ "$fails" -eq 0 ] || { echo "$fails check(s) failed"; exit 1; }
