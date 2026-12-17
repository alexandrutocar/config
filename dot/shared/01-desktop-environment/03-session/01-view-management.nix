{lib, ...}: let
  inherit (lib.attrsets) recursiveUpdate;
  inherit (lib.extra.math) pow seq;
  inherit (lib.lists) foldl';
in {
  wayland = {
    windowManager = {
      river-classic = {
        settings = {
          map = {
            normal =
              {
                # Views
                # -----
                # Super+Q to close the focused view
                "Super Q" = "close";

                # Super+J and Super+K to focus the next/previous view in the layout stack
                "Super J" = "focus-view next";
                "Super K" = "focus-view previous";

                # Super+Shift+J and Super+Shift+K to swap the focused view with the next/previous
                # view in the layout stack
                "Super+Shift J" = "swap next";
                "Super+Shift K" = "swap previous";

                # Super+Return to bump the focused view to the top of the layout stack
                "Super Return" = "zoom";

                # Super+Space to toggle float
                "Super Space" = "toggle-float";

                # Super+F to toggle fullscreen
                "Super F" = "toggle-fullscreen";

                # Floating Views
                # --------------
                # Super+Alt+{H,J,K,L} to move views
                "Super+Alt H" = "move left 100";
                "Super+Alt J" = "move down 100";
                "Super+Alt K" = "move up 100";
                "Super+Alt L" = "move right 100";

                # Super+Alt+Control+{H,J,K,L} to snap views to screen edges
                "Super+Alt+Control H" = "snap left";
                "Super+Alt+Control J" = "snap down";
                "Super+Alt+Control K" = "snap up";
                "Super+Alt+Control L" = "snap right";

                # Super+Alt+Shift+{H,J,K,L} to resize views
                "Super+Alt+Shift H" = "resize horizontal -100";
                "Super+Alt+Shift J" = "resize vertical 100";
                "Super+Alt+Shift K" = "resize vertical -100";
                "Super+Alt+Shift L" = "resize horizontal 100";

                # Outputs
                # -------
                # Super+Period and Super+Comma to focus the next/previous output
                "Super Period" = "focus-output next";
                "Super Comma" = "focus-output previous";

                # Super+Shift+{Period,Comma} to send the focused view to the next/previous output
                "Super+Shift Period" = "send-to-output next";
                "Super+Shift Comma" = "send-to-output previous";
              }
              # Tags
              # ----
              // (
                foldl' recursiveUpdate {} (
                  map (
                    i: let
                      key = ''"${toString i}"'';
                      tag = toString (pow 2 (i - 1));
                    in {
                      # Super [1-9] to focus tag [0-8]
                      "Super ${key}" = "set-focused-tags ${tag}";

                      # Super+Shift [1-9] to tag focused view with tag [0-8]
                      "Super+Shift ${key}" = "set-view-tags ${tag}";

                      # Super+Control [1-9] to toggle focus of tag [0-8]
                      "Super+Control ${key}" = "toggle-focused-tags ${tag}";

                      # Super+Shift+Control [1-9] to toggle tag [0-8] of focused view
                      "Super+Shift+Control ${key}" = "toggle-view-tags ${tag}";
                    }
                  ) (seq 1 9)
                )
              )
              // (let
                tag = toString ((pow 2 32) - 1);
              in {
                # Super 0 to focus all tags
                "Super 0" = "set-focused-tags ${tag}";

                # Super+Shift 0 to tag focused view with all tags
                "Super+Shift 0" = "set-view-tags ${tag}";
              });
          };

          map-pointer = {
            normal = {
              # Super + Left Mouse Button to move views
              "Super BTN_LEFT" = "move-view";

              # Super+Alt + Left Mouse Button to resize views
              "Super+Alt BTN_LEFT" = "resize-view";

              # Super + Middle Mouse Button to toggle float
              "Super BTN_MIDDLE" = "toggle-float";
            };
          };
        };
      };
    };
  };
}
