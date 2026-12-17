_: {
  wayland = {
    windowManager = {
      river-classic = {
        settings = {
          set-repeat = let
            delay = 300; # ms
            rate = 50; # Hz
          in "${toString rate} ${toString delay}";
        };

        extraConfig = ''
          # Input Method
          # ------------
          fcitx5 -d &
          fcitx5-remote -r &
        '';
      };
    };
  };
}
