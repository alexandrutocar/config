{lib, ...}: let
  inherit (lib.modules) mkDefault;
in {
  services = {
    userborn = {
      enable = mkDefault true;
    };
  };

  users = {
    mutableUsers = mkDefault false;
  };
}
