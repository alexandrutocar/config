{
  config,
  lib,
  ...
}: let
  inherit (lib.extra) ip;
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getConfig getGUA getULA shortPathToContainers;
in let
  targetConfig = getConfig target;

  containers = shortPathToContainers config;

  target = containers.intra.${mid};

  mid = "b6cab864-64cc-454d-8647-30348af279da";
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

              rules = {
                networkTraffic = {
                  incoming = [
                    {
                      destinationAddresses = [(target |> getULA)];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [
                            targetConfig.services.tinyproxy.settings.Port
                          ];
                        }
                      ];

                      sourceAddresses = [(containers.intra.e079b57e-4727-4408-8c33-39abaae975d9 |> getULA)];
                    }
                  ];
                  outgoing = [
                    {
                      destinationAddresses = let
                        AS680 = {
                          DE-UNIVERSITAET-BONN-20130319 = ip.network.fromCIDR 6 "2a00:5ba0::/29";
                        };
                      in [
                        AS680.DE-UNIVERSITAET-BONN-20130319
                      ];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [22];
                        }
                      ];

                      sourceAddresses = [(target |> getGUA)];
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
