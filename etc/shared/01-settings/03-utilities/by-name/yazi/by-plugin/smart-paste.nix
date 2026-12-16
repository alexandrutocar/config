{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) smart-paste;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "p";
                run = "plugin smart-paste";
                desc = "Paste into the hovered directory or here";
              }
            ];
          };
        };
      };
    };
  };
}
