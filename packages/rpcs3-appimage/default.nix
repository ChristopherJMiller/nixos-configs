{
  lib,
  appimageTools,
  fetchurl,
  runCommand,
}:

# RPCS3's official Linux build, used instead of nixpkgs' rpcs3: nixpkgs marks
# that one unfree (it vendors wolfSSL, GPL-3.0+, into GPL-2.0-only RPCS3), so
# Hydra never caches it and every bump is a long local compile. This also
# tracks upstream's rolling builds, which Refresher's patches are tested on.
#
# Bump: take the newest build from
#   gh api repos/RPCS3/rpcs3-binaries-linux/releases/latest
# and update `build`, `version` and `hash`.
let
  pname = "rpcs3";
  version = "0.0.43-20606";
  build = "8d6b42e78adae5cc4685b45ecf2f370273e91810";

  appimage = fetchurl {
    url = "https://github.com/RPCS3/rpcs3-binaries-linux/releases/download/build-${build}/rpcs3-v${version}-${builtins.substring 0 8 build}_linux64.AppImage";
    hash = "sha256-S+wsjbxCeBrpXQspNaQwxuidH0GmlBpphHALHxL9v2w=";
  };

  # The AppImage uses the uruntime/DwarFS format, which appimageTools.extract
  # can't read; its own (static) runtime unpacks it instead.
  src = runCommand "${pname}-${version}-extracted" { } ''
    cp ${appimage} app
    chmod +x app
    ./app --appimage-extract >/dev/null
    # squashfs-root is a symlink to the AppDir it unpacks into.
    mv "$(readlink -f squashfs-root)" $out
  '';
in
appimageTools.wrapAppImage {
  inherit pname version src;

  # Host LD_LIBRARY_PATH entries (e.g. a newer alsa-lib) are built against
  # the host glibc and break inside the FHS env, so drop them.
  extraBwrapArgs = [ "--unsetenv LD_LIBRARY_PATH" ];

  extraInstallCommands = ''
    install -Dm444 ${src}/usr/share/applications/rpcs3.desktop -t $out/share/applications
    install -Dm444 ${src}/usr/share/icons/hicolor/scalable/apps/rpcs3.svg -t $out/share/icons/hicolor/scalable/apps
  '';

  meta = {
    description = "PS3 emulator/debugger (official AppImage build)";
    homepage = "https://rpcs3.net/";
    license = lib.licenses.gpl2Only;
    mainProgram = "rpcs3";
    platforms = [ "x86_64-linux" ];
  };
}
