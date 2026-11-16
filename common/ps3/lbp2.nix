# LittleBigPlanet 2 (USA disc, BCUS98245) for ./default.nix, patched to play
# online on Beacon, LBP Union's community server (official LBP servers are
# shut down). Import next to ./default.nix.
#
# One-time setup, all in RPCS3's own window (`rpcs3`):
#   - Configuration > RPCN: create an RPCN account (RPCS3's PSN stand-in).
#   - Configuration > Network: Network Status "Connected", PSN Status "RPCN".
#   - Register at https://beacon.lbpunion.com/register with the same username
#     as the RPCN account (it requires email and 2FA). The first connection
#     from the game then fails with a 403; approve it at
#     https://beacon.lbpunion.com/authentication and reconnect.
#
# To share sessions with friends, put a join key in a file and point
# programs.ps3.games.lbp2.runtimeFiles."plugins/patchwork/patchwork_lobby_password.txt"
# at it; players with the same key can join each other.
{ lib, pkgs, ... }:
let
  ps3 = import ./lib.nix { inherit lib pkgs; };
  lbp = import ./lbp.nix { inherit pkgs; };
  titleId = "BCUS98245";
in
{
  programs.ps3.games.lbp2 = {
    title = "LittleBigPlanet 2";
    inherit titleId;

    disc = ps3.redumpPs3Disc {
      name = "LittleBigPlanet 2 (USA) (En,Fr,Es,Pt)";
      isoHash = "sha1-/FBUbNzEK5v4kDIQJCDS5FSdDUM=";
      keyHash = "sha256-EcloesExLUPZe3tOaPBnyIlCA5b5+NiHGVnU/VuU7tQ=";
    };

    # Every update from 01.01 to 01.33 (there is no 01.19); each only carries
    # the files it changed, so they all install in order.
    updates = ps3.fetchPs3Updates {
      baseUrl = "http://b0.ww.np.dl.playstation.net/tppkg/np/${titleId}/${titleId}_T41/a6d58b51fabc9647";
      # Attribute names sort in install order, which mapAttrsToList keeps.
      updates =
        lib.mapAttrsToList
          (version: hash: {
            file = "UP9000-${titleId}_00-LBP2PATCH0000000-${version}-PE.pkg";
            inherit hash;
          })
          {
            "A0101-V0100" = "sha1-Tl5m0CYK+fWLNgmsZHiSwcf0k+s=";
            "A0102-V0100" = "sha1-R6onWWsZRlR8fJNlyzjhbSIRt/Q=";
            "A0103-V0100" = "sha1-AzDRWjtqreH7354puy8x1CYbQ8E=";
            "A0104-V0100" = "sha1-k0QotgU9RMDJapahJ0JwcVjmDO4=";
            "A0105-V0100" = "sha1-GaZFiRkYmlqwZ4DqBBwXGboro/g=";
            "A0106-V0100" = "sha1-t5hv309R+DMd6TKkBvEwU9BGAGA=";
            "A0107-V0100" = "sha1-XmHv2SqNPZ2vYlaNOz9SjwtR4GA=";
            "A0108-V0100" = "sha1-z9tWLzBx8QK65zcnaHS4lwveGyY=";
            "A0109-V0100" = "sha1-xKSccbK95A0qBEtFTISX6WyzTT0=";
            "A0110-V0100" = "sha1-xG63ijgQ9G4g8d+jE8j0FyXyj2g=";
            "A0111-V0100" = "sha1-ZhU3P2zbFZytYklAHveHWynDQL0=";
            "A0112-V0100" = "sha1-Muvi3mOYbB/srgk2wO31DlvLy9A=";
            "A0113-V0100" = "sha1-vGJq15YU4mDWm9b0tcAHT57LcYc=";
            "A0114-V0100" = "sha1-Ynh7AowGPEiCH4Qd3ireW+qEcHM=";
            "A0115-V0100" = "sha1-yQwt+5yTq2o4v1uHgmax6a7SGio=";
            "A0116-V0100" = "sha1-w0z/IEJoHcIAdc6DIn8HV4xjTeQ=";
            "A0117-V0100" = "sha1-4vFIEFzYK63Hvmn99yhhpWupj9U=";
            "A0118-V0100" = "sha1-OQVb7wXfzGL/mkMNBUrmQS9A9Ug=";
            "A0120-V0100" = "sha1-QToSiNEFNOFt44WWaKZFRe7d0zs=";
            "A0121-V0100" = "sha1-cAm2GgodH5rrE4Uq6T7C3wLiQ3Q=";
            "A0122-V0100" = "sha1-IzFsNceSCPsF0pbD/eFvbJWi98Y=";
            "A0123-V0100" = "sha1-JIdX6BubAlkyxHKh+dEGW5iGyP8=";
            "A0124-V0100" = "sha1-2wFki1JAHSZAc8OxCZECUuAtJhI=";
            "A0125-V0100" = "sha1-ubeMoPNH0KnTfd6Nhb8irDM43wI=";
            "A0126-V0100" = "sha1-LPvrAkESK9qVuf/Ishb+ZhSk1lU=";
            "A0127-V0100" = "sha1-BbfzVBNvueUlNVfGGSADEAM1DtY=";
            "A0128-V0101" = "sha1-rxDQo1Tpo4icmlM2DbKIwd6L1fw=";
            "A0129-V0100" = "sha1-C4SCmKen9cTpHNBCkXGX6Kdpsvo=";
            "A0130-V0100" = "sha1-SnS/NK/FHEGtvJ3g7n+MOded1Gc=";
            "A0131-V0100" = "sha1-TFgqVdB/hmBvmJ08zKCqPO4J5Zg=";
            "A0132-V0100" = "sha1-XMjZoPplCL7V9tBWd+ZQXtZUMWg=";
            "A0133-V0100" = "sha1-d0wHErHkp5cTJS9Ub7vfeqpfK+A=";
          };
    };

    # From https://beacon.lbpunion.com/autodiscover.
    patch = lbp.patchwork {
      inherit titleId;
      server = "http://lighthouse.lbpunion.com/LITTLEBIGPLANETPS3_XML";
    };
  };
}
