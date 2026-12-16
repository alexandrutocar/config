{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) time-travel;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "<A-h>";
                run = "plugin time-travel prev";
                desc = "Previous btrfs/ZFS snapshot of this directory";
              }
              {
                on = "<A-l>";
                run = "plugin time-travel next";
                desc = "Next btrfs/ZFS snapshot of this directory";
              }
              {
                on = "<A-s>";
                run = "plugin time-travel select";
                desc = "Choose a snapshot";
              }
              {
                on = "<A-e>";
                run = "plugin time-travel exit";
                desc = "Leave snapshots";
              }
            ];
          };
        };
      };
    };
  };
}
