{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.strings) getName;
in {
  wayland = {
    windowManager = {
      river-classic = let
        inherit (pkgs) rivercarro;
      in {
        settings = {
          default-layout = getName rivercarro;

          map = {
            normal = let
              layout = command: "send-layout-cmd ${getName rivercarro} \"${command}\"";
            in {
              # ────────────────────────────────────────────────────────────────────────
              # NOTE: Decrease/Increase the main ratio of rivercarro(1)
              # ────────────────────────────────────────────────────────────────────────
              "Super H" = layout "main-ratio -0.05";
              "Super L" = layout "main-ratio +0.05";

              # ────────────────────────────────────────────────────────────────────────
              # NOTE: Change layout orientation.
              # ────────────────────────────────────────────────────────────────────────
              "Super Up" = layout "main-location top";
              "Super Right" = layout "main-location right";
              "Super Down" = layout "main-location bottom";
              "Super Left" = layout "main-location left";

              # ────────────────────────────────────────────────────────────────────────
              # NOTE: Increment/Decrement the main count of rivercarro(1)
              # ────────────────────────────────────────────────────────────────────────
              "Super+Shift H" = layout "main-count +1";
              "Super+Shift L" = layout "main-count -1";
            };
          };
        };

        # ────────────────────────────────────────────────────────────────────────
        # NOTE: Generator stops together with River. River sends the process group
        #       of the init executable SIGTERM on exit.
        # ────────────────────────────────────────────────────────────────────────
        extraConfig = ''
          # Default Layout Generator
          # ------------------------
          ${getExe rivercarro} -inner-gaps 6 -outer-gaps 6 &
        '';
      };
    };
  };
}
