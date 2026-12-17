{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.meta) getExe;

  new-document = pkgs.custom.writeShell "new-document" {
    inputs = with pkgs; [coreutils libnotify libreoffice tofi];
    text = builtins.readFile ./script.bash;
  };
in {
  xdg = {
    desktopEntries = {
      new-document = {
        name = "New Document";
        exec = "${getExe new-document} /tmp";
        type = "Application";

        categories = ["Office"];

        settings = {
          Comment = "Create a LibreOffice document in /tmp";
        };

        terminal = false;
      };
    };
  };

  wayland = {
    windowManager = {
      river-classic = {
        settings = {
          map = {
            normal = {
              "Super N" = "spawn '${getExe new-document} /tmp'";
            };
          };
        };
      };
    };
  };

  programs = {
    yazi = {
      keymap = {
        mgr = {
          prepend_keymap = [
            {
              on = "<A-n>";
              run = "shell --orphan -- ${getExe new-document}";
              desc = "New LibreOffice document here";
            }
          ];
        };
      };
    };
  };
}
