{
  config,
  lib,
  ...
}: let
  inherit (lib.meta) getExe;
in {
  programs = {
    impala = {
      enable = true;

      settings = {
        ascii = false;
      };
    };
  };

  xdg = {
    desktopEntries = {
      impala = {
        name = "Impala";
        genericName = "Wi-Fi Manager";
        exec = getExe config.programs.impala.package;
        type = "Application";

        categories = ["Settings" "Network"];

        settings = {
          Comment = "Manage Wi-Fi connections";
        };

        terminal = true;
      };
    };
  };
}
