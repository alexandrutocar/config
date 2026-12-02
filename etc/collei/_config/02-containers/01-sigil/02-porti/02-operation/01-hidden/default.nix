{
  config,
  lib,
  ...
}: let
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getGUA shortPathToContainers;
  inherit (lib.modules) mkAfter;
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
              modules = recursive ./_config;

              nspawn = {
                settings = {
                  Files = {
                    Bind = [
                      "/state/var/lib/machines/${mid}/var/lib/tor/onion/notes:/var/lib/tor/onion/notes:idmap"
                    ];
                  };
                };
                flags = mkAfter [
                  "--load-credential=credential.secret:%d/credential.secret"
                ];
              };

              rules = {
                networkTraffic = {
                  outgoing = [
                    {
                      destinationAddresses = [
                        # ────────────────────────────────────────────────────────────────────────
                        # NOTE: Relay's addresses change.
                        # ────────────────────────────────────────────────────────────────────────
                        "::/0"
                      ];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [
                            # ────────────────────────────────────────────────────────────────────────
                            # NOTE: Ports are picked by relay operators.
                            # ────────────────────────────────────────────────────────────────────────
                            {
                              from = 1;
                              to = 65535;
                            }
                          ];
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
        # { xxd -r -p <<< "$(systemd-id128 show "d3453405e81e4feaa790fb11a6081c4a" --app-specific=d3acecba-0dad-4cdf-b8c9-381528936c58 --value)"; head -c 4096 /dev/urandom; } | systemd-creds encrypt --name=credential.secret --with-key=host - -
        "credential.secret:${./_secret/credential.secret.encrypted}"
      ];
    };
  };
}
