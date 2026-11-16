# Builders for provisioning PS3 games into RPCS3 (see ./default.nix): disc
# images from Minerva Archive, game updates from Sony's CDN unpacked into a
# dev_hdd0 tree, and launcher icons.
{ lib, pkgs }:
let
  inherit (pkgs) runCommand fetchurl;
in
rec {
  # Minerva Archive (minerva-archive.org, the Myrient mirror) only distributes
  # over BitTorrent, one torrent per collection. Pinned to the v0.3 set.
  minervaTorrents = {
    redumpPs3 = fetchurl {
      name = "minerva-redump-ps3.torrent";
      url = "https://minerva-archive.org/assets/Minerva_Myrient_v0.3/Minerva_Myrient%20-%20Redump%20-%20Sony%20-%20PlayStation%203.torrent";
      hash = "sha256-wo3gIkw5WTnrrSr51JVoRRjVlmzhczzzfVF1Eacw9sc=";
    };
    redumpPs3DiscKeys = fetchurl {
      name = "minerva-redump-ps3-disc-keys.torrent";
      url = "https://minerva-archive.org/assets/Minerva_Myrient_v0.3/Minerva_Myrient%20-%20Redump%20-%20Sony%20-%20PlayStation%203%20-%20Disc%20Keys.torrent";
      hash = "sha256-K02ntkzBQASYfGoRn56vd2DpANXzJxWaUzMixbhiRjA=";
    };
  };

  # One file out of a Minerva torrent, via Transmission with every other file
  # unwanted (the collection torrents are the whole 39 TiB archive). `path` is
  # as `transmission-remote --files` lists it, minus the leading
  # "Minerva_Myrient/". With `unzip`, $out is instead the single member of the
  # downloaded zip matching that glob, so the zip itself never lands in the
  # store. Fixed-output: `hash` is of $out.
  #
  # Like any build, an interrupted fetch starts over. For a big file it can be
  # easier to download it with a desktop client and add the result by hand,
  # which the build then finds as already present:
  #   nix-store --add-fixed sha1 <file renamed to this derivation's name>
  # (sha256 for fetches pinned by a sha256 hash).
  fetchMinerva =
    {
      torrent,
      path,
      hash,
      unzip ? null,
      name ? lib.strings.sanitizeDerivationName (baseNameOf path),
    }:
    runCommand name
      {
        nativeBuildInputs = [
          pkgs.transmission_4
          pkgs.unzip
        ];
        outputHash = hash;
        outputHashMode = "flat";
        impureEnvVars = lib.fetchers.proxyImpureEnvVars;
        # Passed through the environment: Redump names are full of spaces,
        # parentheses and commas.
        torrentPath = "Minerva_Myrient/${path}";
        unzipMember = unzip;
      }
      ''
        export HOME=$TMPDIR
        # Fixed-output builds share the host's network, so stay off the ports
        # a desktop Transmission would hold (RPC 9091, peers 51413).
        rpc=$(shuf -n 1 -i 20000-29999)
        transmission-daemon --foreground --log-level=error \
          --config-dir "$TMPDIR/transmission" \
          --download-dir "$TMPDIR/download" \
          --rpc-bind-address 127.0.0.1 --port "$rpc" --no-auth \
          --peerport "$(shuf -n 1 -i 49152-65535)" --portmap --dht &
        daemon=$!
        trap 'kill $daemon 2>/dev/null || true' EXIT
        remote() { transmission-remote "127.0.0.1:$rpc" "$@" >/dev/null; }
        until remote --list 2>/dev/null; do sleep 1; done

        remote --start-paused --add ${torrent}
        index=$(transmission-remote "127.0.0.1:$rpc" -t 1 --files | awk -v want="$torrentPath" '
          substr($0, length($0) - length(want)) == " " want { sub(":", "", $1); print $1 }')
        if [ -z "$index" ]; then
          echo "fetchMinerva: '$torrentPath' is not in ${torrent}" >&2
          exit 1
        fi
        remote -t 1 --no-get all
        remote -t 1 --get "$index"
        remote -t 1 --start

        # Report once a minute, and give up after 30 minutes without progress
        # rather than hang the build on a swarm with no seeders.
        field() { sed -n "s/^ *$1: //p" <<< "$info"; }
        stalled=0 last=""
        while :; do
          info=$(transmission-remote "127.0.0.1:$rpc" -t 1 --info)
          done=$(field 'Percent Done')
          have=$(field Have)
          echo "fetchMinerva: $done ($have) at $(field 'Download Speed'); peers: $(field Peers)"
          if awk -v p="''${done%\%}" 'BEGIN { exit !(p >= 100) }'; then
            break
          fi
          if [ "$have" = "$last" ]; then stalled=$((stalled + 1)); else stalled=0 last=$have; fi
          if [ "$stalled" -ge 30 ]; then
            echo "fetchMinerva: no progress in 30 minutes" >&2
            exit 1
          fi
          sleep 60
        done
        remote -t 1 --stop

        file="$TMPDIR/download/$torrentPath"
        if [ -z "$unzipMember" ]; then
          mv "$file" $out
        elif [ "$(unzip -Z1 "$file" "$unzipMember" | wc -l)" = 1 ]; then
          unzip -p "$file" "$unzipMember" > $out
        else
          echo "fetchMinerva: expected one '$unzipMember' in $torrentPath:" >&2
          unzip -Z1 "$file" >&2
          exit 1
        fi
      '';

  # A Redump PS3 disc as RPCS3 boots it: the encrypted ISO, plus the disc key
  # RPCS3 needs to read it. `isoHash` is Redump's SHA-1 of the ISO (from the
  # Redump dat; RPCS3 serves it at https://api.rpcs3.net/redump/?api=v1) and
  # `keyHash` Minerva's SHA-256 of the key's zip (from its /rom page).
  redumpPs3Disc =
    {
      name,
      isoHash,
      keyHash,
    }:
    {
      iso = fetchMinerva {
        torrent = minervaTorrents.redumpPs3;
        path = "Redump/Sony - PlayStation 3/${name}.zip";
        unzip = "*.iso";
        name = lib.strings.sanitizeDerivationName "${name}.iso";
        hash = isoHash;
      };
      key =
        runCommand (lib.strings.sanitizeDerivationName "${name}.key")
          {
            nativeBuildInputs = [ pkgs.unzip ];
            keyZip = fetchMinerva {
              torrent = minervaTorrents.redumpPs3DiscKeys;
              path = "Redump/Sony - PlayStation 3 - Disc Keys/${name}.zip";
              name = lib.strings.sanitizeDerivationName "${name}-key.zip";
              hash = keyHash;
            };
          }
          ''
            unzip -p "$keyZip" '*.key' > $out
            [ "$(stat -c %s $out)" = 16 ]
          '';
    };

  # Game update PKGs from Sony's update CDN, in install order. Sony serves
  # them over plain HTTP; the hashes (No-Intro's SHA-1s, from the dat RPCS3
  # serves at https://api.rpcs3.net/nointro/updates/?api=v1) pin them.
  fetchPs3Updates =
    { baseUrl, updates }:
    map (
      { file, hash }:
      fetchurl {
        url = "${baseUrl}/${file}";
        inherit hash;
      }
    ) updates;

  # Unpack update PKGs into a dev_hdd0 tree (game/<TITLE_ID>/...), the way
  # RPCS3's installer does, later PKGs overwriting earlier files.
  installPs3Updates =
    name: updates:
    runCommand "${name}-updates"
      {
        nativeBuildInputs = [ (pkgs.python3.withPackages (ps: [ ps.cryptography ])) ];
      }
      ''
        python3 ${./pkg-extract.py} $out ${lib.escapeShellArgs updates}
      '';

  # PS3 game icons (ICON0.PNG) are 320x176; pad to a square for launchers.
  squareIcon =
    name: png:
    runCommand "${name}-icon.png" { nativeBuildInputs = [ pkgs.imagemagick ]; } ''
      magick ${png} -background none -gravity center -extent 320x320 -resize 256x256 png:$out
    '';
}
