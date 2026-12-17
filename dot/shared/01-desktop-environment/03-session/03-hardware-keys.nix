{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) genAttrs;
  inherit (lib.meta) getExe;

  # ────────────────────────────────────────────────────────────────────────
  # NOTE: Media keys need no modifier and work in normal and in locked mode.
  #       Only keys every keyboard has belong here; the rest are the host's.
  # ────────────────────────────────────────────────────────────────────────
  modes = ["locked" "normal"];
in {
  wayland = {
    windowManager = {
      river-classic = let
        inherit (pkgs.custom.scripts) audio;
        inherit (pkgs) playerctl;
      in {
        settings = {
          map =
            genAttrs modes (_: {
              # Mute/Unmute Toggle
              # ------------------
              "None XF86AudioMute" = "spawn '${getExe audio} /'";
              "Super XF86AudioMute" = "spawn '${getExe audio} /'";

              # MPRIS
              # -----
              "None XF86AudioMedia" = "spawn '${getExe playerctl} play-pause'";
              "None XF86AudioPlay" = "spawn '${getExe playerctl} play-pause'";
              "None XF86AudioPrev" = "spawn '${getExe playerctl} previous'";
              "None XF86AudioNext" = "spawn '${getExe playerctl} next'";
            })
            // {
              "-repeat" = genAttrs modes (_: {
                # Volume Controls
                # ---------------
                "None XF86AudioRaiseVolume" = "spawn '${getExe audio} +'";
                "None XF86AudioLowerVolume" = "spawn '${getExe audio} -'";
                "Super XF86AudioRaiseVolume" = "spawn '${getExe audio} +'";
                "Super XF86AudioLowerVolume" = "spawn '${getExe audio} -'";
              });
            };
        };
      };
    };
  };
}
