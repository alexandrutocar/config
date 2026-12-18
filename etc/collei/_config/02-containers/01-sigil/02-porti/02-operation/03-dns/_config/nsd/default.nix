{
  hostConfig,
  sigil,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.extra) ip url;
  inherit (lib.extra.sigil) getGUA getULA;
  inherit (lib.extra.trivial) mapPipeline;
  inherit (lib.modules) mkForce mkMerge;
in {
  services.nsd = {
    enable = true;

    settings = {
      server = {
        chroot = mkForce "";

        interface =
          (with sigil.self.addresses; [
            ipv4.address
            ipv6.gua
          ])
          |> mapPipeline [(addr: url.interface.fromParts addr 53) url.interface.toNLnetLabs];

        server-count = 1;

        hide-version = true;

        identity = "COLLEI";

        metrics-enable = true;
        metrics-interface = sigil.self |> getULA |> ip.toCompressed;
      };

      remote-control = {
        control-enable = false;
      };

      zone = let
        public = hostConfig.services.sigil.settings.network.ipv4.publicAddress |> ip.toCompressed;
        target = {
          proxy = let
            target = sigil.containers.porti.c8ac5cd5-7563-4e68-9dce-68bb11224eab;
          in {
            _main = {
              ipv4 = public;
              ipv6 = target |> getGUA |> ip.toCompressed;
            };
            forge = {
              ipv4 = public;
              ipv6 = target.addresses.ipv6.extra.gua.forge |> ip.toCompressed;
            };
          };
          dns = {
            ipv4 = public;
            ipv6 = sigil.self |> getGUA |> ip.toCompressed;
          };
        };
      in [
        (pkgs.custom.writeAuthZone "ueuie.earth" {
          AAAA = with target.proxy; [
            _main.ipv6
          ];

          A = with target.proxy; [
            _main.ipv4
          ];

          SOA = {
            nameServer = "vega.ns.ueuie.earth.";
            minimum = 3600;
            serial = 2026121801;
            retry = 3600;
            expire = 1209600;
            refresh = 10800;
            adminEmail = "noc@vega.ns.ueuie.earth";
          };

          NS = [
            "vega.ns.ueuie.earth."
            "dara.ns.ueuie.earth."
            "tara.ns.ueuie.earth."
          ];

          subdomains = mkMerge [
            {
              "feeds" = {
                AAAA = with target.proxy; [
                  _main.ipv6
                ];
                A = with target.proxy; [
                  _main.ipv4
                ];
              };
              "forge" = {
                AAAA = with target.proxy; [
                  forge.ipv6
                ];
                A = with target.proxy; [
                  forge.ipv4
                ];
              };
              "guard" = {
                AAAA = with target.proxy; [
                  _main.ipv6
                ];
                A = with target.proxy; [
                  _main.ipv4
                ];
              };
              "music" = {
                AAAA = with target.proxy; [
                  _main.ipv6
                ];
                A = with target.proxy; [
                  _main.ipv4
                ];
              };
            }
            (let
              AAAA = [
                target.dns.ipv6
              ];
              A = [
                target.dns.ipv4
              ];
            in {
              "vega.ns" = {
                inherit A AAAA;
              };
              "dara.ns" = {
                inherit A AAAA;
              };
              "tara.ns" = {
                inherit A AAAA;
              };
            })
          ];
        })
      ];
    };
  };
}
