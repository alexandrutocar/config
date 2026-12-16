{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) toggle-pane;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "T";
                run = "plugin toggle-pane max-preview";
                desc = "Maximize or restore the preview";
              }
              {
                on = "<A-p>";
                run = "plugin toggle-pane min-preview";
                desc = "Hide or show the preview";
              }
            ];
          };
        };
      };
    };
  };
}
