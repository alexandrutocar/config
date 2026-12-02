{
  config,
  self,
  lib,
  ...
}: let
  inherit (lib.alias) resolvers;
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getULA shortPathToContainers;
  inherit (lib.modules) mkAfter;
in let
  fischlContainers = shortPathToContainers self.nixosConfigurations.fischl.config;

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

              nspawn = {
                settings = {
                  Files = {
                    Bind = [
                      "/state/var/lib/machines/${mid}/var/lib/caddy:/var/lib/caddy:idmap"
                    ];
                  };
                };
                flags = mkAfter [
                  "--load-credential=credential.secret:%d/credential.secret"
                ];
              };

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

                networkTraffic = {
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
                    {
                      destinationAddresses = [
                        # ────────────────────────────────────────────────────────────────────────
                        # NOTE: Let's Encrypt does not guarantee stable address ranges.
                        # ────────────────────────────────────────────────────────────────────────
                        "0.0.0.0/0"
                        "::/0"
                      ];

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
                    }
                  ];
                };
              };
            };
          };
        };
      };
    };
  };

  systemd.services."systemd-nspawn@${mid}" = {
    serviceConfig = {
      LoadCredentialEncrypted = [
        # { xxd -r -p <<< "$(systemd-id128 show "c8ac5cd575634e689dce68bb11224eab" --app-specific=d3acecba-0dad-4cdf-b8c9-381528936c58 --value)"; head -c 4096 /dev/urandom; } | systemd-creds encrypt --name=credential.secret --with-key=host - -
        "credential.secret:${./_secret/credential.secret.encrypted}"
      ];
    };
  };
}
