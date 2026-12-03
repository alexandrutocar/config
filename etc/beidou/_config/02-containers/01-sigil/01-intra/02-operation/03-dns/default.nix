{
  config,
  lib,
  ...
}: let
  inherit (lib.alias) resolvers;
  inherit (lib.extra) url;
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getConfig getGUA getULA shortPathToContainers;
  inherit (lib.extra.trivial) mapPipeline;
in let
  targetConfig = getConfig target;

  containers = shortPathToContainers config;

  target = containers.intra.${mid};

  mid = "cd4e7991-27fc-425b-9f9c-a0b3ec1b4f1a";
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

                      allowedTraffic = let
                        ports = targetConfig.services.unbound.settings.server.interface |> mapPipeline (with url.interface; [fromNLnetLabs getPort]);
                      in [
                        {
                          protocol = "tcp";
                          inherit ports;
                        }
                        {
                          protocol = "udp";
                          inherit ports;
                        }
                      ];

                      sourceAddresses = import ./_config/unbound/_facts/rules/incoming.nix {
                        inherit containers lib;
                      };
                    }
                  ];
                  outgoing = [
                    {
                      destinationAddresses = resolvers.cloudflare.standard.ipv6;

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [853];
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
