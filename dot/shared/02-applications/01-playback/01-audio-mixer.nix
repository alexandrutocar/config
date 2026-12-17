{
  config,
  lib,
  ...
}: let
  inherit (lib.meta) getExe;
in {
  programs = {
    wiremix = {
      enable = true;
    };
  };

  xdg = {
    desktopEntries = {
      wiremix = {
        name = "Wiremix";
        genericName = "Audio Mixer";
        exec = getExe config.programs.wiremix.package;
        type = "Application";

        categories = ["Utility" "Settings" "ConsoleOnly"];

        settings = {
          Comment = "Configure audio device settings";
        };

        terminal = true;
      };
    };
  };
}
