{
  lib,
  buildDotnetModule,
  fetchFromGitHub,
  dotnetCorePackages,
}:

# Refresher (LittleBigRefresh's LBP patcher) driven headlessly: a tiny console
# front end (./RefresherHeadless) over Refresher.Core that runs the same
# "Patch LBP1/2/3 for RPCS3" pipeline as the GUI. LBP Union only approves
# Refresher for connecting to Beacon, since it installs the Patchwork security
# plugin; the plugin binaries ship in Refresher.Core/Resources, so the
# Refresher version pins Patchwork too.
#
# Bump: change `version` and `hash`, then regenerate deps.json with
#   nix build --impure --expr '((import <nixpkgs> { }).callPackage ./packages/refresher { }).fetch-deps'
#   ./result packages/refresher/deps.json
# (or the equivalent through this flake's pinned nixpkgs).
buildDotnetModule rec {
  pname = "refresher-headless";
  version = "2.3.4";

  src = fetchFromGitHub {
    owner = "LittleBigRefresh";
    repo = "Refresher";
    tag = "v${version}";
    # SPRXPatcher (the EBOOT -> plugin loader patch) is a submodule.
    fetchSubmodules = true;
    hash = "sha256-bx1MZok+aCh6JLstOwJf/IqWzO/dSD9C56aLW0JrrtE=";
  };

  postUnpack = ''
    cp -r ${./RefresherHeadless} $sourceRoot/RefresherHeadless
    chmod -R u+w $sourceRoot/RefresherHeadless
  '';

  projectFile = "RefresherHeadless/RefresherHeadless.csproj";
  nugetDeps = ./deps.json;
  dotnet-sdk = dotnetCorePackages.sdk_9_0;
  dotnet-runtime = dotnetCorePackages.runtime_9_0;
  executables = [ "refresher-headless" ];

  meta = {
    description = "Headless LittleBigPlanet RPCS3 patcher (Refresher + Patchwork)";
    homepage = "https://github.com/LittleBigRefresh/Refresher";
    license = lib.licenses.gpl3Only;
    mainProgram = "refresher-headless";
    platforms = [ "x86_64-linux" ];
  };
}
