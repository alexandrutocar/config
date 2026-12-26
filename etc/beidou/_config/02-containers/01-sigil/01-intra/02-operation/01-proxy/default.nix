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

  target = containers.intra.${mid};

  mid = "e079b57e-4727-4408-8c33-39abaae975d9";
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
                  incoming = let
                    destinationAddresses = [(target |> getULA)];
                  in
                    # PORT-BY-PORT RULE
                    # -----------------
                    [
                      {
                        inherit destinationAddresses;

                        allowedTraffic = [
                          {
                            protocol = "tcp";
                            ports = [80];
                          }
                        ];

                        # ────────────────────────────────────────────────────────────────────────
                        # NOTE: Only Keqing may need a .mobileconfig profile.
                        # ────────────────────────────────────────────────────────────────────────
                        sourceAddresses = let
                          allowedHosts =
                            (with radii.site; [
                              keqing
                            ])
                            |> map (h: h.hostAddress);
                        in
                          allowedHosts;
                      }
                      {
                        inherit destinationAddresses;

                        allowedTraffic = [
                          {
                            protocol = "tcp";
                            ports = [443];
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
                      {
                        inherit destinationAddresses;

                        allowedTraffic = [
                          {
                            protocol = "tcp";
                            ports = [8443];
                          }
                        ];

                        sourceAddresses = let
                          allowedHosts =
                            (with radii.site; [
                              albedo
                            ])
                            |> map (h: h.hostAddress);
                        in
                          allowedHosts;
                      }
                      {
                        inherit destinationAddresses;

                        allowedTraffic = [
                          {
                            protocol = "tcp";
                            ports = [11434];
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
