{
  config,
  lib,
  ...
}: let
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getConfig getULA shortPathToContainers;
in let
  targetConfig = getConfig target;

  containers = shortPathToContainers config;

  target = containers.intra.${mid};

  mid = "a8e714de-f158-49fc-958a-9176f25d2973";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          intra = {
            ${mid} = {
              persistence = {
                stores = {
                  state = [
                    {
                      path = "/var/lib/davis/homes";
                      type = "directory";
                    }
                    {
                      path = "/var/lib/davis/public";
                      type = "directory";
                    }
                    {
                      path = "/var/lib/davis/data.db";
                      type = "file";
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
                  incoming = [
                    {
                      destinationAddresses = [(target |> getULA)];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = targetConfig.services.davis.nginx.listen |> map (l: l.port);
                        }
                      ];

                      sourceAddresses = [(containers.intra.e079b57e-4727-4408-8c33-39abaae975d9 |> getULA)];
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
