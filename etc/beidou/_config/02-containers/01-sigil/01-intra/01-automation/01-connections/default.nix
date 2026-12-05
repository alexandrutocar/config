{
  config,
  lib,
  ...
}: let
  inherit (lib.extra) ip;
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getConfig getGUA getULA shortPathToContainers;
  inherit (lib.modules) mkAfter;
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
              modules = recursive ./_config;

              nspawn = {
                flags = mkAfter [
                  "--load-credential=credential.secret:%d/credential.secret"
                ];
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

  systemd.services."systemd-nspawn@${mid}" = {
    serviceConfig = {
      LoadCredentialEncrypted = [
        # { xxd -r -p <<< "$(systemd-id128 show "b6cab86464cc454d864730348af279da" --app-specific=d3acecba-0dad-4cdf-b8c9-381528936c58 --value)"; head -c 4096 /dev/urandom; } | systemd-creds encrypt --name=credential.secret --with-key=host+tpm2 - -
        "credential.secret:${./_secret/credential.secret.encrypted}"
      ];
    };
  };
}
