{
  config,
  lib,
  ...
}: let
  inherit (lib.alias) resolvers;
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getConfig getULA shortPathToContainers toInternet;
in let
  targetConfig = getConfig target;

  containers = shortPathToContainers config;

  target = containers.intra.${mid};

  mid = "d86c8e1c-2bcd-4d2f-a3b2-7962afc28a51";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          intra = {
            ${mid} = {
              persistence = {
                stores = {
                  media = [
                    {
                      path = "/var/lib/models";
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
                    Bind = [
                      "/dev/nvidiactl"
                      "/dev/nvidia0"
                      "/dev/nvidia-uvm"
                    ];
                  };
                };
              };

              rules = {
                networkTraffic = {
                  incoming = [
                    {
                      destinationAddresses = [(target |> getULA)];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [
                            targetConfig.services.ollama.port
                          ];
                        }
                      ];

                      sourceAddresses = [(containers.intra.e079b57e-4727-4408-8c33-39abaae975d9 |> getULA)];
                    }
                  ];
                  outgoing = [
                    {
                      destinationAddresses = resolvers.cloudflare.block-malware-and-adult-content.ipv4;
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
                      sourceAddresses = [target.addresses.ipv4.address];
                    }
                    (toInternet ["ipv4" "ipv6"] {
                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [443];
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

  systemd.services."systemd-nspawn@${mid}" = {
    serviceConfig = {
      DeviceAllow = [
        "/dev/nvidiactl rw"
        "/dev/nvidia0 rw"
        "char-nvidia-uvm rw"
      ];
    };
  };
}
