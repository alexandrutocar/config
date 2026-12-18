{
  config,
  self,
  lib,
  ...
}: let
  inherit (lib.alias) resolvers;
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getULA shortPathToContainers toInternet;
in let
  containers = shortPathToContainers config;

  target = containers.porti.${mid};

  mid = "c8ac5cd5-7563-4e68-9dce-68bb11224eab";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          porti = {
            ${mid} = {
              persistence = {
                stores = {
                  state = [
                    {
                      path = "/var/lib/caddy";
                      type = "directory";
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

                ipv6 = {
                  extra = {
                    gua = {
                      forge = "::f2c8:fd9a:f7ba:0c09";
                    };
                  };
                };
              };

              modules = recursive ./_config;

              rules = {
                publishedPorts = let
                  http = [
                    {
                      protocol = "tcp";
                      port = 80;
                    }
                  ];
                  quic = [
                    {
                      protocol = "tcp";
                      port = 443;
                    }
                    {
                      protocol = "udp";
                      port = 443;
                    }
                  ];
                  ssh = [
                    {
                      protocol = "tcp";
                      port = 22;
                    }
                  ];
                in
                  http ++ quic ++ ssh;

                networkTraffic = let
                  beidouContainers = shortPathToContainers self.nixosConfigurations.beidou.config;
                  fischlContainers = shortPathToContainers self.nixosConfigurations.fischl.config;
                in {
                  incoming = let
                    sourceAddresses = ["::/0" "0.0.0.0/0"];
                  in [
                    {
                      inherit sourceAddresses;

                      destinationAddresses = with target.addresses; [
                        ipv4.address
                        ipv6.gua
                      ];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [80 443];
                        }
                        {
                          protocol = "udp";
                          ports = [443];
                        }
                      ];
                    }
                    {
                      inherit sourceAddresses;

                      destinationAddresses = with target.addresses; [
                        ipv4.address
                        ipv6.extra.gua.forge
                      ];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [443 22];
                        }
                        {
                          protocol = "udp";
                          ports = [443];
                        }
                      ];
                    }
                    {
                      destinationAddresses = [(target |> getULA)];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [443];
                        }
                        {
                          protocol = "udp";
                          ports = [443];
                        }
                      ];

                      sourceAddresses = let
                        allowedContainers =
                          (with fischlContainers.porti; [
                            ea3680ca-4e51-4e86-b467-7f85d573834e
                          ])
                          |> map getULA;
                      in
                        allowedContainers;
                    }
                  ];
                  outgoing = [
                    {
                      destinationAddresses =
                        (with beidouContainers.porti; [
                          a8b775b8-23ee-449c-af49-808d47c28308
                        ])
                        |> map getULA;

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [8080];
                        }
                      ];

                      sourceAddresses = [(target |> getULA)];
                    }
                    {
                      destinationAddresses =
                        (with fischlContainers.porti; [
                          c4a54e9b-fab6-4f57-ad12-3cfc34c950ab
                          d48613b3-adb4-41a6-9433-129b925a5a6b
                        ])
                        |> map getULA;

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [8080];
                        }
                      ];

                      sourceAddresses = [(target |> getULA)];
                    }
                    {
                      destinationAddresses =
                        (with fischlContainers.porti; [
                          ea3680ca-4e51-4e86-b467-7f85d573834e
                        ])
                        |> map getULA;

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [22 8080];
                        }
                      ];

                      sourceAddresses = [(target |> getULA)];
                    }
                    {
                      destinationAddresses = with resolvers.cloudflare.standard; ipv4 ++ ipv6;

                      allowedTraffic = [
                        {
                          protocol = "udp";
                          ports = [53];
                        }
                        {
                          protocol = "tcp";
                          ports = [53];
                        }
                      ];

                      sourceAddresses = with target.addresses; [
                        ipv4.address
                        ipv6.gua
                      ];
                    }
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
