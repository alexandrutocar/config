{pkgs, ...}: {
  environment = {
    systemPackages = with pkgs; [
      trash-cli
    ];
  };

  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) restore;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "u";
                run = "plugin restore";
                desc = "Restore the last deleted files from the trash";
              }
            ];
          };
        };
      };
    };
  };
}
