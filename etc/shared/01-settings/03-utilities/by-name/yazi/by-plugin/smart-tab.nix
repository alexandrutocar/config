{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) smart-tab;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = ["t" "t"];
                run = "plugin smart-tab";
                desc = "New tab with the hovered directory";
              }
            ];
          };
        };
      };
    };
  };
}
