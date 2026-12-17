{pkgs, ...}: {
  home = {
    packages = with pkgs; [
      uwsm
    ];
  };

  wayland = {
    windowManager = {
      river-classic = {
        enable = true;

        # ────────────────────────────────────────────────────────────────────────
        # NOTE: Imports DISPLAY, WAYLAND_DISPLAY, XDG_CURRENT_DESKTOP,
        #       NIXOS_OZONE_WL, XCURSOR_THEME and XCURSOR_SIZE into
        #       the systemd and D-Bus activation environment, then
        #       restarts river-session.target, at the end of River's init.
        # ────────────────────────────────────────────────────────────────────────
        systemd = {
          enable = true;
        };

        settings = {
          declare-mode = "passthrough";

          map = {
            normal = {
              "Super F11" = "enter-mode passthrough";
            };

            passthrough = {
              "Super F11" = "enter-mode normal";
            };
          };
        };
      };
    };
  };
}
