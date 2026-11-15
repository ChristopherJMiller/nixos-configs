# common/devbox/zed.nix
#
# Zed editor for the `dev` user in the devbox (home-manager). Zed draws with
# Vulkan; in the VM that is the Venus virtio-gpu forwarded to rowlett's RX
# 6600 (guest.nix, GPU section). If Zed ever warns about a "software emulated
# GPU" (llvmpipe), Venus didn't come up: `vulkaninfo --summary` should list
# "Virtio-GPU Venus". The warning has a Skip button for that session.
#
# Settings are merged, not owned: home-manager writes the keys below into
# ~/.config/zed/settings.json on every activation and leaves everything else
# there alone, so changes made in Zed's UI stick unless they touch these keys.
# The flip side: deleting a key here (or an extension from the list) does not
# delete it from settings.json; remove it there by hand too.
# Extensions named here are installed by Zed itself on first launch.
#
# The package comes from the unstable set: 26.05 stable is stuck on Zed 1.3,
# and Zed ships weekly.
pkgs-unstable:
{ lib, pkgs, ... }:
let
  # A literal ESC: Nix strings have no \u escapes, JSON does.
  esc = builtins.fromJSON ''"\u001b"'';
in
{
  programs.zed-editor = {
    enable = true;
    package = pkgs-unstable.zed-editor;

    # On zeditor's PATH (as a suffix, so a project's direnv/devshell tools win).
    # Node needs no entry: the nixpkgs package already puts nodejs on Zed's
    # PATH, which it prefers over downloading its own.
    extraPackages = with pkgs; [
      # Nix: language server + the formatter the repo's devshell uses.
      nixd
      nixfmt
    ];

    extensions = [
      # Theme + file icons, matching the rest of the desktop.
      "catppuccin"
      "catppuccin-icons"
      # Languages the fleet uses (Rust, Bash, Markdown, JSON, YAML are built
      # in; the old "basher" extension is now suppressed by Zed).
      "nix"
      "toml"
      "dockerfile"
      "docker-compose"
      "just"
      "make"
      "github-actions"
      "git-firefly" # .gitignore, commit messages, git rebase todo
      "env" # .env files
      "crates-lsp" # latest-version hints in Cargo.toml
    ];

    userSettings = {
      theme = {
        mode = "dark";
        light = "Catppuccin Latte";
        dark = "Catppuccin Macchiato";
      };
      icon_theme = {
        mode = "dark";
        light = "Catppuccin Latte";
        dark = "Catppuccin Macchiato";
      };

      # Same fonts as GTK and kitty (desktop.nix, ../terminal.nix); the
      # terminal needs the Nerd Font for the p10k prompt glyphs.
      ui_font_family = "Atkinson Hyperlegible Next";
      ui_font_size = 15;
      buffer_font_family = "JetBrainsMono Nerd Font";
      buffer_font_size = 14;
      terminal = {
        font_family = "JetBrainsMono Nerd Font";
        font_size = 13;
      };

      format_on_save = "on";

      # git.realliance.net has no "forgejo" in its name, so Zed can't guess
      # the provider; this makes commit hashes and permalinks link there.
      git_hosting_providers = [
        {
          provider = "forgejo";
          name = "Realliance";
          base_url = "https://git.realliance.net";
        }
      ];

      languages.Nix = {
        language_servers = [
          "nixd"
          "!nil"
        ];
        formatter.external = {
          command = lib.getExe pkgs.nixfmt;
          arguments = [ ];
        };
      };

      # Coding agents in the Agent Panel over ACP (Agent Client Protocol): Zed
      # shows their edits as reviewable diffs, follows them through files and
      # takes @-mentions. They reuse the CLIs' own logins in ~/.claude and
      # ~/.codex. Use the nixpkgs adapters ("custom") rather than Zed's ACP
      # registry: the registry's Claude adapter is a downloaded, dynamically
      # linked binary, and these call the exact claude/codex that
      # home.nix/ai-tools.nix install (same store paths).
      # Prefer the full TUI instead? The Agent Panel's Terminal Threads run
      # `claude`, `codex` or `pi` in a terminal inside the panel.
      agent_servers = {
        "Claude Code" = {
          type = "custom";
          command = lib.getExe pkgs-unstable.claude-agent-acp;
        };
        "Codex" = {
          type = "custom";
          command = lib.getExe pkgs-unstable.codex-acp;
        };
        # Pi has no ACP of its own. pi-acp (github.com/svkozak/pi-acp) is a
        # community adapter (0.0.x, from the ACP registry, installed by Zed
        # through npm) that drives the `pi` on PATH. Expect rough edges.
        "pi-acp".type = "registry";
      };
    };

    # From Pi's terminal-setup docs: Zed's terminal doesn't send these keys the
    # way Pi (and Claude Code, for shift-enter = newline) expect.
    userKeymaps = [
      {
        context = "Terminal";
        bindings = {
          "shift-enter" = [
            "terminal::SendText"
            "${esc}[13;2u"
          ];
          "ctrl--" = [
            "terminal::SendText"
            "${esc}[45;5u"
          ];
          "ctrl-alt-]" = [
            "terminal::SendText"
            "${esc}[93;7u"
          ];
        };
      }
    ];
  };
}
