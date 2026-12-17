{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) genAttrs recursiveUpdate;
  inherit (lib.meta) getExe;

  # ────────────────────────────────────────────────────────────────────────
  # NOTE: Specified keys work in normal and in locked mode,
  #       except the screenshot key.
  # ────────────────────────────────────────────────────────────────────────
  modes = ["locked" "normal"];
in {
  wayland = {
    windowManager = {
      river-classic = let
        inherit (pkgs.custom.scripts) brightness camera-privacy microphone-privacy screen;
      in {
        settings = {
          map =
            recursiveUpdate (genAttrs modes (_: {
              # ────────────────────────────────────────────────────────────────────────
              # NOTE: Camera and the microphone toggles.
              # ────────────────────────────────────────────────────────────────────────
              "None XF86WebCam" = "spawn '${getExe camera-privacy}'";
              "Super XF86WebCam" = "spawn '${getExe camera-privacy}'";
              "None XF86AudioMicMute" = "spawn '${getExe microphone-privacy}'";
              "Super XF86AudioMicMute" = "spawn '${getExe microphone-privacy}'";
            })) {
              normal = {
                # ────────────────────────────────────────────────────────────────────────
                # NOTE: Take a screenshot.
                # ────────────────────────────────────────────────────────────────────────
                "Shift+Super S"
                /*
                (Fn+F11)
                */
                = "spawn '${getExe screen}'";
              };
            }
            // {
              "-repeat" = genAttrs modes (_: {
                # ────────────────────────────────────────────────────────────────────────
                # NOTE: Screen backlight brightness controls.
                # ────────────────────────────────────────────────────────────────────────
                "None XF86MonBrightnessUp" = "spawn '${getExe brightness} +'";
                "None XF86MonBrightnessDown" = "spawn '${getExe brightness} -'";
                "Super XF86MonBrightnessUp" = "spawn '${getExe brightness} +'";
                "Super XF86MonBrightnessDown" = "spawn '${getExe brightness} -'";
              });
            };
        };
      };
    };
  };

  # ────────────────────────────────────────────────────────────────────────
  # NOTE: Indicator counterpart of the XF86AudioMicMute key.
  #       Shows that the microphone is muted.
  # ────────────────────────────────────────────────────────────────────────
  services = {
    microphone-privacy-indicator = {
      enable = true;
    };
  };
}
