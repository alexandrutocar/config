{
  config,
  lib,
  ...
}: let
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) shortPathToContainers toInternet;
in let
  containers = shortPathToContainers config;

  target = containers.porti.${mid};

  mid = "d3453405-e81e-4fea-a790-fb11a6081c4a";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          porti = {
            ${mid} = {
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
                    Bind = [
                      "/state/var/lib/machines/${mid}/var/lib/tor/onion/notes:/var/lib/tor/onion/notes:idmap"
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
                          # ────────────────────────────────────────────────────────────────────────
                          # NOTE: Ports are picked by relay operators.
                          # ────────────────────────────────────────────────────────────────────────
                          ports = [
                            {
                              from = 1;
                              to = 65535;
                            }
                          ];
                        }
                      ];

                      sourceAddresses = with target.addresses; [ipv4.address ipv6.gua];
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
