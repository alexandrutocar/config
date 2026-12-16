{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) confirm-quit;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "q";
                run = "plugin confirm-quit";
                desc = "Quit (asks if several tabs are open)";
              }
            ];
          };
        };
      };
    };
  };
}
