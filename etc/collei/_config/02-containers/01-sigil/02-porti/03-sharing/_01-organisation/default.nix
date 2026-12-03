{
  config,
  lib,
  ...
}: let
  inherit (lib.alias) radii;
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getULA shortPathToContainers;
in let
  containers = shortPathToContainers config;

  target = containers.porti.${mid};
  mid = "c7f4d370-8043-46c8-97ae-39417237ac82";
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

              modules = recursive ./_config;

              nspawn = {
                settings = {
                  Files = {
                    Bind = [
                      "/state/var/lib/machines/${mid}/var/lib/stalwart:/var/lib/stalwart:idmap"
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
                            8080 # HTTP (Stalwart)
                          ];
                        }
                      ];

                      sourceAddresses = let
                        allowedHosts =
                          (with radii.site; [
                            albedo
                            keqing
                          ])
                          |> map (h: h.hostAddress);
                      in
                        allowedHosts;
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
