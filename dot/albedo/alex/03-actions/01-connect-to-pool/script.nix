{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.meta) getExe;
in {
  xdg = {
    desktopEntries = {
      connect-to-pool = {
        name = "Connect to Pool";
        exec = let
          script = pkgs.custom.writeShell "connect-to-pool" {
            inputs = with pkgs; [curl findutils foot libnotify pup tofi];
            text = builtins.readFile ./script.bash;
            env = {
              SSL_CERT_FILE = ./certificate/gsg.informatik.uni-bonn.de.chain.pem;
            };
          };
        in "${getExe script}";

        type = "Application";

        categories = ["System"];

        settings = {
          Comment = "Connect (safely) to one of university pool machines.";
        };

        terminal = false;
      };
    };
  };
}
