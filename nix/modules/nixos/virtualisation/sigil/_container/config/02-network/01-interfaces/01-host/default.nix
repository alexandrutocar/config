{
  sigil,
  lib,
  ...
}: let
  inherit (lib.extra) ip;
  inherit (lib.lists) optional;

  anywhere = {
    ipv6 = ip.network.fromCIDR 6 "::/0";
    ipv4 = ip.network.fromCIDR 4 "0.0.0.0/0";
  };

  # Null unless the container has IPv4.
  ipv4 = sigil.self.addresses.ipv4.address;
in {
  systemd = {
    network = {
      networks = {
        "10-host0" = {
          networkConfig = {
            IPv6AcceptRA = false;
            IPv6LinkLocalAddressGenerationMode = "none";
          };

          matchConfig = {
            Name = "host0";
          };

          addresses =
            [
              {
                # The host0 end, on the container side.
                Address = ip.toCIDR sigil.linkLocal.ipv6.container;
              }
            ]
            # The host's gateway toward the container. Never a source
            # address: the host has no route back to it.
            ++ optional (ipv4 != null) {
              Address = ip.toCIDR sigil.linkLocal.ipv4.container;
            };

          routes =
            [
              {
                Destination = ip.toCIDR anywhere.ipv6;
                # The ve-* end, on the host side.
                Gateway = ip.toCompressed sigil.linkLocal.ipv6.host;
                GatewayOnLink = true;
              }
            ]
            ++ optional (ipv4 != null) {
              Destination = ip.toCIDR anywhere.ipv4;
              # The ve-* end, on the host side.
              Gateway = ip.toCompressed sigil.linkLocal.ipv4.host;
              GatewayOnLink = true;
              # The container's own address (on lo), not its link-local one.
              PreferredSource = ip.toCompressed ipv4;
            };
        };
      };
    };
  };
}
