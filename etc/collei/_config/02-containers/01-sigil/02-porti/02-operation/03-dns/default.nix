{
  config,
  lib,
  ...
}: let
  inherit (lib.extra) url;
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getConfig shortPathToContainers;
  inherit (lib.extra.trivial) mapPipeline;
  inherit (lib.lists) concatMap unique;
in let
  targetConfig = getConfig target;

  containers = shortPathToContainers config;

  target = containers.porti.${mid};

  mid = "baa45f8a-4c43-41ed-bcc6-5365c1c4a555";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          porti = {
            ${mid} = {
              credential = {
                secret = ./_secret/credential.secret.encrypted;
              };

              addresses = {
                ipv4 = {
                  enable = true;
                };
              };

              modules = recursive ./_config;

              rules = let
                dns = {
                  ports =
                    targetConfig.services.nsd.settings.server.interface
                    |> mapPipeline (with url.interface; [fromNLnetLabs getPort])
                    |> unique;
                  protocols = ["tcp" "udp"];
                };
              in {
                networkTraffic = {
                  incoming = [
                    {
                      destinationAddresses = with target.addresses; [
                        ipv4.address
                        ipv6.gua
                      ];

                      allowedTraffic =
                        dns.protocols
                        |> map (protocol: {
                          inherit (dns) ports;
                          inherit protocol;
                        });

                      sourceAddresses = ["0.0.0.0/0" "::/0"];
                    }
                  ];
                };
                publishedPorts = dns.ports |> concatMap (port: dns.protocols |> map (protocol: {inherit protocol port;}));
              };
            };
          };
        };
      };
    };
  };
}
