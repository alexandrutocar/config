{config, ...}: {
  home = {
    sessionVariables = {
      TERMINAL = "foot";
    };
  };

  xdg = {
    terminal-exec = {
      enable = true;

      settings = {
        default = ["foot.desktop"];
      };
    };
  };

  programs = {
    foot = {
      enable = true;

      settings = {
        main = {
          font = "Tamsyn:size=11";
        };

        colors-dark = {
          background = "000000";
        };
      };
    };
  };

  wayland = {
    windowManager = {
      river-classic = {
        settings = {
          map = {
            normal = {
              "Super+Shift Return" = "spawn ${config.home.sessionVariables.TERMINAL}";
            };
          };
          rule-add = {
            "-app-id" = {
              "'foot'" = {
                "-title" = {
                  "'*'" = "float";
                };
              };
            };
          };
        };
      };
    };
  };
}
