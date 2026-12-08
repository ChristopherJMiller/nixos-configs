{ pkgs }:

# SDDM with one upstream fix backported from after 0.21.0:
#
#  0001  Keep the greeter running after a successful login (sddm da0b64d).
#        In 0.21.0 the Wayland greeter quits by itself right after login, so
#        its KWin is torn down while sddm-helper switches to the session's
#        VT. logind resetting the greeter's VT at the wrong moment makes the
#        kernel drop the pending switch, and VT_WAITACTIVE blocks until SDDM
#        gives up ("Session started false" at 30 s, "sddm-helper exited with
#        2" at 90 s). That strands a Plasma session under systemd --user, and
#        every later login is a black screen until it's stopped. With the
#        patch, SDDM stops the greeter 5 s after the session has started.
#        The "Greeter stopped. HELPER_OTHER_ERROR" it now logs is harmless.
#
# Use with `import`, not callPackage: callPackage would replace the .override
# that the NixOS SDDM module needs (it passes extraPackages).
#
# Drop this once nixpkgs ships an SDDM newer than 0.21.0.
pkgs.kdePackages.sddm.override {
  sddm-unwrapped = pkgs.kdePackages.sddm.unwrapped.overrideAttrs (oldAttrs: {
    patches = (oldAttrs.patches or [ ]) ++ [
      ./0001-greeter-outlives-login.patch
    ];
  });
}
