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
          withKey = "host+tpm2";
        };
      };

      storage = {
        blobs = {
          root = "/blobs";
          zfsDataset = "pool/blobs";
        };

        media = {
          root = "/media";
          zfsDataset = "data/media";
        };

        state = {
          root = "/state";
          zfsDataset = "pool/state";
        };
      };

      network = let
        systemSite = addresses.on-prem.specht;
      in {
        inherit (radii.site.${hostName}) hostAddress;

        gua = {
          prefix = systemSite.hosts.${hostName}.managedNetworks.ipv6.gua;
        };

        ula = {
          inherit (radii.site.${hostName}) prefix;
        };

        ipv4 = {
          prefix = "100.64.0.0/16";

          publicAddress = systemSite.hosts.${hostName}.ipv4.lan |> ip.address.singleHostRoute;
        };
      };
    };
  };
}
