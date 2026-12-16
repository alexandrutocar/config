{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault;
in {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) mount;
      };

      settings = {
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = "M";
                run = "plugin mount";
                desc = "Mount, unmount and eject drives";
              }
            ];
          };
        };
      };
    };
  };

  services = {
    udisks2 = {
      enable = mkDefault true;
    };
  };
}
