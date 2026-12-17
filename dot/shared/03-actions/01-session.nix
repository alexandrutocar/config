{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.meta) getExe getExe';
in let
  screen-locker = getExe pkgs.custom.scripts.screen-locker;
  systemctl = getExe' pkgs.systemd "systemctl";
  uwsm = getExe pkgs.uwsm;
in {
  wayland = {
    windowManager = {
      river-classic = {
        settings = {
          map = {
            normal = {
              "Super S" = "spawn '${screen-locker}'";

              "Super+Shift E" = "spawn '${uwsm} stop'";
            };
          };
        };
      };
    };
  };

  xdg = {
    desktopEntries = {
      lock = {
        name = "Lock";
        exec = screen-locker;
        type = "Application";

        categories = ["System"];

        settings = {
          Comment = "Lock the screen";
        };

        terminal = false;
      };

      logout = {
        name = "Log Out";
        exec = "${uwsm} stop";
        type = "Application";

        categories = ["System"];

        settings = {
          Comment = "End the session";
        };

        terminal = false;
      };

      reboot = {
        name = "Reboot";
        exec = "${systemctl} reboot";
        type = "Application";

        categories = ["System"];

        settings = {
          Comment = "Reboot the system";
        };

        terminal = false;
      };

      shutdown = {
        name = "Shutdown";
        exec = "${systemctl} poweroff";
        type = "Application";

        categories = ["System"];

        settings = {
          Comment = "Power system off";
        };

        terminal = false;
      };
    };
  };
}
