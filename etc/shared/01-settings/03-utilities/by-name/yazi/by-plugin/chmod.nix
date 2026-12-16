{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) chmod;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = ["c" "m"];
                run = "plugin chmod";
                desc = "chmod the selected files";
              }
            ];
          };
        };
      };
    };
  };
}
