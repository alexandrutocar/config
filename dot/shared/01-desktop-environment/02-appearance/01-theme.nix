{lib, ...}: let
  inherit (lib.extra.colors) hexToBin;
in {
  gtk = let
    shared = {
      extraCss = ''
        headerbar.default-decoration {
          margin-bottom: 50px;
          margin-top: -100px;
        }
      '';

      extraConfig = {
        gtk-dialogs-use-header = false;
      };
    };
  in {
    colorScheme = "dark";

    enable = true;
    gtk3 = shared;
    gtk4 = shared;
  };

  qt = {
    enable = true;

    style = {
      name = "adwaita-dark";
    };
  };

  wayland = {
    windowManager = {
      river-classic = {
        settings = {
          # Background (if no Wallpaper)
          # ----------------------------
          background-color = hexToBin "#000000";

          # View Borders
          # ------------
          border-color-focused = hexToBin "#93a1a1";
          border-color-unfocused = hexToBin "#586e75";
        };
      };
    };
  };
}
