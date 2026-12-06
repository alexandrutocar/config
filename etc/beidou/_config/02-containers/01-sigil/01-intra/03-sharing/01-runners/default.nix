{
  config,
  lib,
  ...
}: let
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) shortPathToContainers toInternet;
in let
  containers = shortPathToContainers config;

  target = containers.intra.${mid};

  mid = "fe616e36-c9d0-4ba9-8938-436e75ef0dc0";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          intra = {
            ${mid} = {
              persistence = {
                stores = {
                  blobs = [
                    {
                      path = "/var/lib/containers";
                      type = "directory";
                      copy = [];
                    }
                  ];
                };
              };

              credential = {
                secret = ./_secret/credential.secret.encrypted;
              };

              addresses = {
                ipv4 = {
                  enable = true;
                };
              };

              modules = recursive ./_config;

              nspawn = {
                settings = {
                  Files = {
                    BindReadOnly = [
                      "/nix/var/nix/daemon-socket:/nix/var/nix/daemon-socket"
                    ];
                  };
                };
              };

              rules = {
                networkTraffic = {
                  outgoing = [
                    (toInternet ["ipv4" "ipv6"] {
                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [443];
                        }
                      ];

                      sourceAddresses = with target.addresses; [
                        ipv4.address
                        ipv6.gua
                      ];
                    })
                  ];
                };
              };
            };
          };
        };
      };
    };
  };
}
