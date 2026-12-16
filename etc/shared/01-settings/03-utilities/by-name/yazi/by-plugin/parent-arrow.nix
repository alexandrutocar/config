{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) parent-arrow;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "K";
                run = "plugin parent-arrow -1";
                desc = "Previous sibling directory";
              }
              {
                on = "J";
                run = "plugin parent-arrow 1";
                desc = "Next sibling directory";
              }
            ];
          };
        };
      };
    };
  };
}
