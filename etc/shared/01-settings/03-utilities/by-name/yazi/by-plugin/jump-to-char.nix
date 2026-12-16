{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) jump-to-char;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "f";
                run = "plugin jump-to-char";
                desc = "Jump to the next file starting with a character";
              }
            ];
          };
        };
      };
    };
  };
}
