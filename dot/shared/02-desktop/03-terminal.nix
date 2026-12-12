_: {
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

  wayland.windowManager.river.settings = {
    rule-add."-app-id"."'foot'"."-title" = {
      "'Yazi: *'"."dimensions" = "750 500";
      "'*'" = "float";
    };
  };
}
