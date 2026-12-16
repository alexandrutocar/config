{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) bypass;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "l";
                run = "plugin bypass smart-enter";
                desc = "Enter directory (skipping single-folder chains) or open file";
              }
              {
                on = "h";
                run = "plugin bypass reverse";
                desc = "Leave directory (skipping single-folder chains)";
              }
            ];
          };
        };
      };
    };
  };
}
