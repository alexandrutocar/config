{
  config,
  self,
  lib,
  ...
}: let
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getConfig getULA shortPathToContainers;
in let
  targetConfig = getConfig target;

  containers = shortPathToContainers config;

  target = containers.porti.${mid};

  mid = "a8dd2ef7-86c8-4a7e-af8a-b3f98a2f31d3";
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
                      path = "/var/lib/postgresql";
                      type = "directory";
                    }
                    {
                      path = "/var/lib/redis";
                      type = "directory";
                    }
                    {
                      path = "/var/lib/stalwart";
                      type = "directory";
                    }
                  ];
                };
              };

              credential = {
                secret = ./_secret/credential.secret.encrypted;
              };

              modules = recursive ./_config;

              rules = {
                networkTraffic = {
                  incoming = let
                    colleiContainers = shortPathToContainers self.nixosConfigurations.collei.config;
                  in [
                    {
                      destinationAddresses = [(target |> getULA)];
                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [
                            8080 # HTTP (Stalwart)
                            targetConfig.services.postgresql.settings.port
                            targetConfig.services.redis.servers.stalwart.port
                          ];
                        }
                      ];
                      sourceAddresses = [(colleiContainers.porti.c7f4d370-8043-46c8-97ae-39417237ac82 |> getULA)];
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
}
