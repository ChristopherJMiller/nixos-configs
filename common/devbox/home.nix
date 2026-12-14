# common/devbox/home.nix
#
# home-manager config for the `dev` user inside the devbox microVM.
# Reuses the fleet's shared terminal and coding CLI modules so the terminal
# experience (theme, p10k prompt, keybindings, Claude Code) matches celebi
# and rowlett. Everything stateful lives under /home/dev, which is the
# persistent 180G volume — so gh auth, repos and caches survive reboots.
#
# Takes pkgs-unstable (for coding CLIs) the same way the host home.nix
# files do; wired in flake.nix.
pkgs-unstable:
{ pkgs, ... }:

let
  claude = import ../claude-code.nix pkgs-unstable;

  # devbox-specific context appended to the shared user CLAUDE.md, so agents
  # running in the VM know the lay of the land (persistent workspace, HTTPS
  # git, signed commits). The shared base stays the single source of truth.
  devboxTips = ''

    ## devbox VM

    - This is the `devbox` dev VM. Your workspace is `/home/dev` — a persistent
      volume that survives reboots; put repos and long-lived state there.
    - Git uses **HTTPS via the `gh` CLI** (GitHub) and the `fj` CLI
      (Forgejo, git.realliance.net): `git push` over HTTPS just works once
      `gh auth login` / `fj auth login` have been run. Do NOT switch remotes
      to SSH.
    - **Commits are GPG-signed** with Chris's key. His SSH and GPG keys
      (`~/.gnupg`) are served by one gpg-agent (also the SSH agent) that keeps
      them unlocked for 48 h after Chris enters a passphrase. While the
      signing key is locked, `git commit` pops a pinentry and, if nobody
      answers within 60 s, fails with "gpg failed to sign the data". Then ask
      Chris to run `gpg-unlock` and retry. Do NOT bypass or change signing
      (`--no-gpg-sign`, `-c commit.gpgsign=false`, editing git config).
    - Jujutsu (`jj`) is installed. It signs with the same key at
      `jj git push` (not when commits are written), so a locked key fails the
      push the same way: ask Chris to run `gpg-unlock`, then retry.
    - Docker is available for builds and containers.
    - Firefox and Chromium are installed. For browser automation, launch
      `chromium-agent` in the desktop session (or `chromium-agent --headless`
      over SSH), then connect to `http://127.0.0.1:9222` using CDP. It uses a
      separate persistent profile under `~/.local/state/chromium-agent`.
    - Claude Code, Codex and Pi are installed. Pi supports GitHub Copilot:
      start `pi`, then `/login` and choose **GitHub Copilot**. Logins and
      sessions live in this persistent home and are not managed by Nix.
      Pi reads this same CLAUDE.md (see common/pi.nix).
    - **Networking / tailnets.** Outbound traffic goes straight out the VM's
      normal network. The PERSONAL tailnet
      (`tailscale`; `*.taildca8.ts.net`) is inbound-only in userspace mode: it
      cannot be reached directly from here — for the rare outbound trip to a
      personal peer, prefix the command with `via-home` or use `home-ssh`.
      Never set proxy env globally.
  '';
in
{
  imports = [
    ../terminal.nix
    (import ../ai-tools.nix pkgs-unstable)
    ./desktop.nix
    ./browser.nix
    # Shared XFCE look and panels (green here, from fleet.theme.accent).
    ../xfce
    (import ./zed.nix pkgs-unstable)
    # fj CLI + realliance OAuth client ID + FJ_FALLBACK_HOST; the matching git
    # credential helper is in guest.nix's /etc/gitconfig.
    (import ../forgejo.nix).homeModule
  ];

  home.username = "dev";
  home.homeDirectory = "/home/dev";
  home.stateVersion = "25.11";

  # Bottom panel launchers (common/xfce); the label defaults to "devbox".
  fleet.xfce = {
    manageGtk = true;
    launchers = [
      { name = "Kitty"; exec = "kitty"; icon = "kitty"; }
      { name = "Firefox"; exec = "firefox"; icon = "firefox"; }
      { name = "Zed"; exec = "zeditor"; icon = "zed"; }
      { name = "Files"; exec = "thunar"; icon = "org.xfce.thunar"; }
      { name = "Chromium"; exec = "chromium"; icon = "chromium"; }
      { name = "System Monitor"; exec = "xfce4-taskmanager"; icon = "org.xfce.taskmanager"; }
      { name = "Screenshot"; exec = "xfce4-screenshooter"; icon = "org.xfce.screenshooter"; }
    ];
  };

  # Shared user CLAUDE.md extended with the devbox-specific tips above. Pi
  # links ~/.pi/agent/CLAUDE.md to it (common/pi.nix), so no AGENTS.md here:
  # it would take precedence over that link.
  home.file = claude.files // {
    ".claude/CLAUDE.md".text = claude.files.".claude/CLAUDE.md".text + devboxTips;
    ".codex/AGENTS.md".text = devboxTips;
  };

  # Claude Code (unstable channel package + the shared CLAUDE.md memory).
  # gh/git themselves are installed at the system level (guest.nix) so their
  # auth/config stays unmanaged — `gh auth login` writes freely and agents
  # can drive pushes over HTTPS with no SSH agent in the way.
  home.packages = [
    claude.package
    # Jujutsu (`jj`); its identity/signing config is system-wide in
    # guest.nix (/etc/jj/config.toml), so ~/.config/jj stays writable.
    pkgs-unstable.jujutsu
  ]
  ++ (with pkgs; [
    # Unlocked repos (luma-homeops…) call a bare `git-crypt` as a required
    # filter, so git fails in them without it on PATH. Keys: ~/Fastmail/Keys
    # on the hosts.
    git-crypt
    ripgrep
    jq
    yq-go
    fd
    xclip
    gnumake
  ]);

  programs.home-manager.enable = true;
}
