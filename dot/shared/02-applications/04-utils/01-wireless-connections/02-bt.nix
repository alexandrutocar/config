{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.meta) getExe;
in {
  home = {
    packages = with pkgs; [
      bluetui
    ];
  };

  xdg = {
    desktopEntries = {
      bluetui = {
        name = "Bluetui";
        genericName = "Bluetooth Manager";
        exec = getExe pkgs.bluetui;
        type = "Application";

        categories = ["Settings" "HardwareSettings"];

        settings = {
          Comment = "Manage Bluetooth devices";
        };

        terminal = true;
      };
    };
  };
}
