{
  hostName,
  lib,
  ...
}: let
  inherit (lib.alias) addresses radii;
  inherit (lib.extra) ip;
in {
  services.sigil = {
    enable = true;

    settings = {
      systemd = {
        credential.secret = {
          withKey = "host";
        };
      };

      storage = {
        state = {
          root = "/state";
          zfsDataset = "pool/state";
        };
      };

      network = let
        systemSite = addresses.provider.hetzner-cloud-server;
      in {
        inherit (radii.site.${hostName}) hostAddress;

        gua = {
          prefix = systemSite.hosts.${hostName}.managedNetworks.ipv6.gua;
        };

        ula = {
          inherit (radii.site.${hostName}) prefix;
        };

        ipv4 = {
          prefix = "100.65.0.0/16";

          publicAddress = systemSite.hosts.${hostName}.ipv4.wan |> ip.address.singleHostRoute;
        };
      };
    };
  };
}
