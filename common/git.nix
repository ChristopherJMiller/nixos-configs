# common/git.nix
#
# Shared git config for the `chris` user across every desktop host
# (rowlett / celebi / wailmer). One place for the fleet-wide policy:
#
#   * SSH is preferred for GitHub and Forgejo (git.realliance.net, the main
#     forge). The ed25519 key (git@chrismiller.xyz, ~/Fastmail/Keys/ssh) is
#     served by gpg-agent (../configuration.nix), which keeps it unlocked for
#     a day; a locked key pops pinentry. SSH remotes stay SSH, and
#     `url.pushInsteadOf` sends every push to an https:// remote over SSH too,
#     so pushing needs no gh / fj login. Fetches from an https:// remote stay
#     HTTPS: anonymous for public repos, through the gh / fj credential
#     helpers below for private ones (`gh auth login` / `fj auth login`). The
#     fj side (client ID, credential helper, FJ_FALLBACK_HOST) lives in
#     ./forgejo.nix, shared with the devbox.
#
#   * NO commit/tag signing. GPG signing can't run non-interactively — it
#     blocks on a pinentry prompt — so `signByDefault` fought every remote /
#     agent-driven commit (the graphical popup that started all this). Sign
#     deliberately with `git commit -S` if you ever need to; no key is wired
#     up by default.
#
# The devbox guest's system-level /etc/gitconfig (common/devbox/guest.nix)
# differs in two ways: its git is HTTPS-only (SSH remotes are rewritten to
# HTTPS via gh / fj), and it DOES sign every commit. Its gpg-agent keeps the
# key unlocked for 48 h and times pinentry out after 60 s, so a locked key
# fails a commit rather than hanging it.
{ pkgs, ... }:
let
  forgejo = import ./forgejo.nix;
  forgejoHost = forgejo.host;
in
{
  imports = [ forgejo.homeModule ];

  programs.git = {
    enable = true;
    lfs.enable = true;
    settings = {
      user.name = "Christopher Miller";
      user.email = "git@chrismiller.xyz";
      init.defaultBranch = "main";
      push.autoSetupRemote = true;

      # No signing — see header.
      commit.gpgsign = false;
      tag.gpgSign = false;

      # HTTPS fetches of private repos: gh for GitHub + gists, fj for Forgejo.
      credential = {
        "https://github.com".helper = "!${pkgs.gh}/bin/gh auth git-credential";
        "https://gist.github.com".helper = "!${pkgs.gh}/bin/gh auth git-credential";
        "https://${forgejoHost}".helper = "${forgejo.credentialHelper pkgs}";
      };

      # Push over SSH even when the remote is https:// — see header.
      url."git@github.com:".pushInsteadOf = "https://github.com/";
      url."git@${forgejoHost}:".pushInsteadOf = "https://${forgejoHost}/";
    };
  };
}
