{
  lib,
  stdenvNoCC,
  fetchurl,
  runCommand,
  writeShellApplication,
  makeDesktopItem,
  copyDesktopItems,
  imagemagick,
  chromium,
}:

# Xbox Cloud Gaming as its own app: Chromium in --app mode on a dedicated
# profile (its own Microsoft sign-in, cookies and settings, apart from
# everyday browsing), with Better xCloud built in.
#
# Hardware decoding needs no flags: the stock Chromium 155 wrapper runs on
# Wayland and decodes WebRTC H.264/HEVC/VP9/AV1 through VA-API
# (VaapiVideoDecoder) on celebi's Radeon 760M. The launcher's "Video Decode
# Status" action opens chrome://gpu in this profile to check. Don't add a
# second --enable-features here without folding in the wrapper's: Chromium
# keeps only the last one.
let
  # Bump: change the version, then take the hash from the build error (or
  # `nix store prefetch-file <url>`).
  betterXcloudVersion = "6.7.13";
  betterXcloud = fetchurl {
    url = "https://github.com/redphx/better-xcloud/releases/download/v${betterXcloudVersion}/better-xcloud.user.js";
    hash = "sha256-IpO0cLrinNCZFi5aKNd/vVMr91vqmTDn61QX/1cU25Q=";
  };

  # The userscript is `@grant none`, so it needs no userscript manager: an
  # unpacked extension injects it into the page's own JS world at
  # document_start, with its @match/@exclude headers as the patterns. It only
  # works on the classic www.xbox.com/play site; if that redirects to
  # play.xbox.com, use "Exit preview" from the profile menu there.
  extension =
    runCommand "better-xcloud-extension-${betterXcloudVersion}"
      {
        manifest = builtins.toJSON {
          manifest_version = 3;
          name = "Better xCloud";
          version = betterXcloudVersion;
          description = "Better xCloud userscript (github.com/redphx/better-xcloud), bundled by Nix";
          content_scripts = [
            {
              matches = [
                "https://www.xbox.com/*/play*"
                "https://www.xbox.com/*/auth/msa?*loggedIn*"
              ];
              exclude_matches = [ "https://www.xbox.com/*/xbox-game-pass/play-day-one" ];
              js = [ "better-xcloud.user.js" ];
              run_at = "document_start";
              world = "MAIN";
            }
          ];
        };
        passAsFile = [ "manifest" ];
      }
      ''
        mkdir $out
        cp $manifestPath $out/manifest.json
        cp ${betterXcloud} $out/better-xcloud.user.js
      '';

  # `xbox-cloud-gaming --browser [url...]` opens a normal window on the same
  # profile (extensions, chrome://gpu, sign-in trouble); otherwise the xCloud
  # app window. A second launch hands off to the running instance.
  launcher = writeShellApplication {
    name = "xbox-cloud-gaming";
    text = ''
      args=(
        --user-data-dir="''${XDG_STATE_HOME:-$HOME/.local/state}/xbox-cloud-gaming"
        --class=xbox-cloud-gaming
        --no-first-run
        --no-default-browser-check
        --load-extension=${extension}
      )
      if [ "''${1-}" = --browser ]; then
        shift
        exec ${lib.getExe chromium} "''${args[@]}" "$@"
      fi
      exec ${lib.getExe chromium} "''${args[@]}" --app=https://www.xbox.com/play "$@"
    '';
  };

  desktopItem = makeDesktopItem {
    name = "xbox-cloud-gaming";
    desktopName = "Xbox Cloud Gaming";
    genericName = "Cloud Game Streaming";
    comment = "Stream Game Pass games from the cloud";
    exec = lib.getExe launcher;
    icon = "xbox-cloud-gaming";
    # --app windows ignore --class and take a Wayland app_id from the launch
    # URL and profile name, so match that for the taskbar icon. --browser
    # windows do use --class, which matches this file's name.
    startupWMClass = "chrome-www.xbox.com__play-Default";
    categories = [ "Game" ];
    keywords = [
      "xbox"
      "xcloud"
      "game pass"
    ];
    actions = {
      browser = {
        name = "Open Profile in Browser Window";
        exec = "${lib.getExe launcher} --browser https://www.xbox.com/play";
      };
      extensions = {
        name = "Extensions";
        exec = "${lib.getExe launcher} --browser chrome://extensions";
      };
      gpu = {
        name = "Video Decode Status";
        exec = "${lib.getExe launcher} --browser chrome://gpu";
      };
    };
  };
in
stdenvNoCC.mkDerivation {
  pname = "xbox-cloud-gaming";
  version = betterXcloudVersion;

  dontUnpack = true;
  nativeBuildInputs = [
    copyDesktopItems
    imagemagick
  ];
  desktopItems = [ desktopItem ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin
    ln -s ${lib.getExe launcher} $out/bin/xbox-cloud-gaming
    for size in 16 24 32 48 64 128 256 512; do
      dir=$out/share/icons/hicolor/''${size}x''${size}/apps
      mkdir -p $dir
      magick ${./icon.png} -resize ''${size}x''${size} $dir/xbox-cloud-gaming.png
    done
    runHook postInstall
  '';

  passthru = { inherit extension launcher; };

  meta = {
    description = "Xbox Cloud Gaming in a dedicated Chromium app profile, with Better xCloud";
    homepage = "https://www.xbox.com/play";
    platforms = lib.platforms.linux;
    mainProgram = "xbox-cloud-gaming";
  };
}
