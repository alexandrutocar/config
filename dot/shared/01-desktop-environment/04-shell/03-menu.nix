{
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.meta) getExe;
in {
  programs = {
    tofi = {
      enable = true;

      settings = {
        # Behavior
        # --------
        require-match = false;
        hide-input = false;
        terminal = config.home.sessionVariables.TERMINAL;

        # Padding
        # -------
        padding-top = 17;
        padding-left = 17;
        clip-to-padding = false;

        # Colors
        # ------
        text-color = "#AAAAAA";
        prompt-color = "#FFFFFF";
        selection-color = "#AAAAAA";
        selection-match-color = "#FFFFFF";
        background-color = "#000000";

        # Font
        # ----
        font = "Tamsyn";
        font-size = 15;

        # Prompt
        # ------
        prompt-text = "Run:";
        prompt-padding = 17;

        # Layout
        # ------
        horizontal = true;
        width = "68%";
        height = 55;
        min-input-width = 300;
        result-spacing = 17;

        # Borders
        # -------
        outline-width = 0;
        border-width = 1;
        border-color = "#AAAAAA";
      };
    };
  };

  wayland = {
    windowManager = {
      river-classic = {
        settings = {
          map = {
            normal = {
              "Super A" = "spawn '${getExe pkgs.custom.scripts.launcher}'";
            };
          };
        };
      };
    };
  };
}
