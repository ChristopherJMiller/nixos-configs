# LittleBigPlanet (1/2/3) online through a community server: Refresher's
# RPCS3 patch, which also installs the Patchwork security plugin that LBP
# Union's Beacon requires (it blocks the force-join exploit and adds join
# keys).
{ pkgs }:
let
  refresher = pkgs.callPackage ../../packages/refresher { };
in
{
  # A game `patch` (see ./default.nix): from the installed updates, builds the
  # files to lay over dev_hdd0 -- the patched game/<titleId>/USRDIR/EBOOT.BIN,
  # plugins/patchwork.sprx and plugins/patchwork/patchwork_url.txt. `server`
  # is the game server URL that the server's AutoDiscover endpoint
  # (<site>/autodiscover) reports, which is what the Refresher GUI writes.
  #
  # The join key (plugins/patchwork/patchwork_lobby_password.txt) stays out of
  # the store; set it through the game's runtimeFiles. Without one Patchwork
  # picks a random key, so nobody can join your sessions.
  patchwork =
    { titleId, server }:
    installed:
    pkgs.runCommand "${titleId}-patchwork-${refresher.version}"
      {
        nativeBuildInputs = [ refresher ];
      }
      ''
        hdd0=$TMPDIR/dev_hdd0
        game=$hdd0/game/${titleId}
        mkdir -p $game/USRDIR $hdd0/home/00000001
        cp ${installed}/game/${titleId}/PARAM.SFO $game/
        cp ${installed}/game/${titleId}/USRDIR/EBOOT.BIN $game/USRDIR/
        chmod -R u+w $hdd0

        HOME=$TMPDIR refresher-headless $hdd0 ${titleId} ${server}

        mkdir -p $out/game/${titleId}/USRDIR
        cp $game/USRDIR/EBOOT.BIN $out/game/${titleId}/USRDIR/
        cp -r $hdd0/plugins $out/
      '';
}
