{
  hostName,
  lib,
  ...
}: let
  inherit (lib.alias) radii;
in {
  services.sigil = {
    enable = true;

    settings = {
      systemd = {
        credential.secret = {
          withKey = "host+tpm2";
        };
      };

      network = {
        inherit (radii.site.${hostName}) hostAddress;

        ula = {
          inherit (radii.site.${hostName}) prefix;
        };

        ipv4 = {
          prefix = "100.66.0.0/16";
        };
      };
    };
  };
}
