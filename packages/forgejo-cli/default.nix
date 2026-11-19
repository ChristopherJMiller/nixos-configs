# packages/forgejo-cli/default.nix
#
# nixpkgs' forgejo-cli (fj) 0.6.0 plus one patch: `fj actions retry <run>`,
# which releases the CI jobs that ci-dispatch holds in a run through the
# forge's release route. The patch touches src/, localization/ and
# Cargo.toml/Cargo.lock (it adds reqwest as a direct dependency), so the
# vendored crates are re-fetched from the patched lock file.
{ forgejo-cli, rustPlatform }:
let
  patches = [ ./actions-retry.patch ];
in
forgejo-cli.overrideAttrs (o: {
  patches = (o.patches or [ ]) ++ patches;
  cargoDeps = rustPlatform.fetchCargoVendor {
    inherit (o) src;
    inherit patches;
    hash = "sha256-SxBrs+LQSnpkiTiVbfMa6yw22IkEHB/6en6MX4OwC3o=";
  };
})
