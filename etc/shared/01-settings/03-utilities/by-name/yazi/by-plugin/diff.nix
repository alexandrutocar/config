{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) diff;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "<A-d>";
                run = "plugin diff";
                desc = "Diff the selected file with the hovered one (patch to clipboard)";
              }
            ];
          };
        };
      };
    };
  };
}
