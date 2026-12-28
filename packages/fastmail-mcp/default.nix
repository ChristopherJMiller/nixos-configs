{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  nodejs,
  sqlite,
  makeWrapper,
}:

buildNpmPackage rec {
  pname = "fastmail-mcp";
  version = "1.17.3";

  src = fetchFromGitHub {
    owner = "ChristopherJMiller";
    repo = "fastmail-mcp";
    rev = "22942093184492d5c202af51152f9d170ea5de45";
    hash = "sha256-JVR2UAZVeyxcEDyuDAKfiUecaBqx5x3ILXOyw3kRtHE=";
  };

  npmDepsHash = "sha256-4ZP9QrAzFhXvGYj3YzdDYpYhcU0nA8+N3ruK07ehj4s=";

  nativeBuildInputs = [ makeWrapper ];

  postInstall = ''
    wrapProgram $out/bin/fastmail-mcp \
      --prefix PATH : ${lib.makeBinPath [ nodejs sqlite ]}
  '';

  meta = {
    description = "MCP server for Fastmail API integration";
    homepage = "https://github.com/ChristopherJMiller/fastmail-mcp";
    license = lib.licenses.mit;
    mainProgram = "fastmail-mcp";
    platforms = lib.platforms.all;
  };
}
