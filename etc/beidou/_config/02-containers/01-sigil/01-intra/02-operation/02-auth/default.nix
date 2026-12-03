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

  mid = "c38a828e-58a7-49af-894d-ba02f936d211";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          intra = {
            ${mid} = {
              credential = {
                secret = ./_secret/credential.secret.encrypted;
              };

              modules = recursive ./_config;

              nspawn = {
                settings = {
                  Files = {
                    Bind = [
                      "/state/var/lib/machines/${mid}/var/lib/lldap/users.db:/var/lib/lldap/users.db:idmap"
                      "/state/var/lib/machines/${mid}/var/lib/pocket-id:/var/lib/pocket-id:idmap"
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
                            targetConfig.services.lldap.settings.http_port
                            targetConfig.services.pocket-id.settings.PORT
                          ];
                        }
                      ];

                      sourceAddresses = [(containers.intra.e079b57e-4727-4408-8c33-39abaae975d9 |> getULA)];
                    }
                    {
                      destinationAddresses = [(target |> getULA)];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [
                            targetConfig.services.lldap.settings.ldap_port
                          ];
                        }
                      ];

                      sourceAddresses = [(containers.intra.a8e714de-f158-49fc-958a-9176f25d2973 |> getULA)];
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
