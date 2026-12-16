{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) smart-filter;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "F";
                run = "plugin smart-filter";
                desc = "Filter as you type";
              }
            ];
          };
        };
      };
    };
  };
}
