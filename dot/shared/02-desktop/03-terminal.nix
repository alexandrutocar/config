_: {
  home = {
    sessionVariables = {
      TERMINAL = "foot";
    };
  };

  programs = {
    foot = {
      enable = true;

      settings = {
        main.font = "Tamsyn:size=11";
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
