# The XFCE session's GTK + xfwm4 theme: Catppuccin Macchiato in the host's
# accent, plus the host identity CSS (an accent line under the top panel and
# the whisker menu's host name in the accent). Plain function; used by
# ./default.nix.
{
  pkgs,
  accent,
  # Lowercase "#rrggbb" for the accent (common/theme/palette.nix).
  accentHex,
}:

let
  baseName = "catppuccin-macchiato-${accent}-standard";
  name = "catppuccin-macchiato-${accent}-xfce";

  # catppuccin-gtk 1.0.3 ships xfwm4/themerc but none of the title-bar PNGs:
  # build.py copies them from patches/xfwm4/generated/, a dir only its
  # separate inkscape script (generate_assets.py) creates, and from the wrong
  # path at that (missing sources/). xfwm4 accepts a themerc-only theme and
  # draws windows with NO title bar, buttons or border. Render them here the
  # way that script does: Colloid's dark xfwm4 SVG with the title-bar greys
  # swapped for Macchiato base (focused) and mantle (unfocused).
  base =
    (pkgs.catppuccin-gtk.override {
      variant = "macchiato";
      accents = [ accent ];
    }).overrideAttrs
      (old: {
        nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.inkscape ];
        postInstall = (old.postInstall or "") + ''
          export HOME=$TMPDIR
          svg=$TMPDIR/xfwm4-assets.svg
          ids=sources/colloid/src/assets/xfwm4/assets.txt
          sed -e 's/#242424/#24273a/g' -e 's/#2c2c2c/#1e2030/g' \
            sources/patches/xfwm4/assets-dark.svg > $svg
          for screen in :96 -hdpi:144 -xhdpi:192; do
            dir=$out/share/themes/${baseName}''${screen%%:*}/xfwm4
            actions=
            for id in $(cat $ids); do
              actions+="export-id:$id;export-id-only;export-dpi:''${screen##*:};"
              actions+="export-filename:$dir/$id.png;export-do;"
            done
            inkscape --actions="$actions" $svg
            # inkscape exits 0 even when an export fails.
            [ "$(ls $dir/*.png | wc -l)" -eq "$(wc -w < $ids)" ]
          done
        '';
      });

  # xfce4-panel 4.20 names each panel window `panel-<id>`; whiskermenu's
  # button is `whiskermenu-button`. Panels in dark mode load gtk-dark.css,
  # everything else gtk.css, so both get it.
  identityCss = ''

    /* Host identity (common/xfce): accent line under the top panel, host name
       on the menu button in the accent. */
    #panel-1 { border-bottom: 2px solid ${accentHex}; }
    #whiskermenu-button label { color: ${accentHex}; font-weight: bold; }
  '';
in
pkgs.runCommand name
  {
    inherit identityCss;
    passAsFile = [ "identityCss" ];
    passthru.themeName = name;
  }
  ''
    mkdir -p $out/share/themes
    for variant in "" -hdpi -xhdpi; do
      src=${base}/share/themes/${baseName}$variant
      [ -d "$src" ] || continue
      cp -r --no-preserve=mode "$src" "$out/share/themes/${name}$variant"
    done
    theme=$out/share/themes/${name}
    for css in gtk.css gtk-dark.css; do
      cat $identityCssPath >> "$theme/gtk-3.0/$css"
    done
    sed -i 's/${baseName}/${name}/g' "$theme/index.theme"
    # Copied links must still resolve inside the renamed theme.
    [ -z "$(find $out -xtype l)" ]
    ls "$theme"/xfwm4/*.png > /dev/null
  ''
