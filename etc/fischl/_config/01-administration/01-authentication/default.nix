{
  self,
  lib,
  ...
}: let
  inherit (lib.lists) singleton;
in {
  imports = singleton (self + "/etc/shared/01-settings/01-administration");

  environment.persistence = {
    "/state" = {
      directories = [
        "/var/lib/nixos"
      ];
    };
  };
}
