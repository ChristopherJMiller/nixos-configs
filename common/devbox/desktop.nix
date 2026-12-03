# devbox's XFCE session, beyond the shared look and panels in common/xfce
# (themed in devbox's green accent there): no screen locking or blanking
# (RDP), no session ssh-agent, kitty and Firefox as the preferred apps, and
# Clipman in the tray.
{ ... }:
{
  xfconf.settings = {
    xfce4-screensaver = {
      "saver/enabled" = false;
      "saver/idle-activation/enabled" = false;
      "lock/enabled" = false;
      "lock/saver-activation/enabled" = false;
    };
    xfce4-power-manager = {
      "xfce4-power-manager/lock-screen-suspend-hibernate" = false;
      "xfce4-power-manager/dpms-enabled" = false;
      "xfce4-power-manager/blank-on-ac" = 0;
      "xfce4-power-manager/inactivity-on-ac" = 0;
    };
    xfce4-session = {
      "shutdown/LockScreen" = false;
      # Don't start xfce4-session's own ssh-agent: it would claim
      # SSH_AUTH_SOCK for the session and the systemd user manager, hiding
      # gpg-agent, which is the SSH agent here (guest.nix, GnuPG section).
      "startup/ssh-agent/enabled" = false;
    };
  };

  # XFCE's preferred terminal is independent of $TERMINAL.
  xdg.configFile."xfce4/helpers.rc".text = ''
    TerminalEmulator=kitty
    WebBrowser=firefox
  '';
  xdg.dataFile."xfce4/helpers/kitty.desktop".text = ''
    [Desktop Entry]
    Type=X-XFCE-Helper
    Name=Kitty
    Icon=kitty
    X-XFCE-Category=TerminalEmulator
    X-XFCE-Binaries=kitty;
    X-XFCE-Commands=kitty;
    X-XFCE-CommandsWithParameter=kitty -e %s;
  '';

  # Clipman as a standalone tray daemon — the panel *plugin* "clipman"
  # doesn't load on current XFCE, so run the daemon and let it live in the
  # systray instead. Clipboard history works the same.
  xdg.configFile."autostart/xfce4-clipman.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Clipman
    Exec=xfce4-clipman
    Terminal=false
    StartupNotify=false
    X-XFCE-Autostart-enabled=true
  '';
}
