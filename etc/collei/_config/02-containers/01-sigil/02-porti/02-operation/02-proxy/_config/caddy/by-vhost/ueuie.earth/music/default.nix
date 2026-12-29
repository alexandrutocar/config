{
  config,
  sigil,
  lib,
  self,
  ...
}: let
  inherit (lib.extra) ip url;
  inherit (lib.extra.sigil) getULA shortPathToContainers;
in let
  fischlContainers = shortPathToContainers self.nixosConfigurations.fischl.config;
in let
  serverDomain = "music.ueuie.earth";
  serverOrigin = url.mkOrigin "https" serverDomain null;
in {
  services = {
    caddy = {
      virtualHosts = {
        ${serverOrigin} = {
          listenAddresses =
            (with sigil.self.addresses; [
              ipv4.address
              ipv6.gua
            ])
            |> map ip.toCompressed;

          logFormat = ''
            output file ${config.services.caddy.logDir}/${serverDomain}.access.log
            format json
          '';

          extraConfig = let
            upstream = let
              target = fischlContainers.porti.d48613b3-adb4-41a6-9433-129b925a5a6b;
            in
              url.mkInterface (target |> getULA) 8080;
          in ''
            tls {
              issuer acme {
                email acme@ueuie.earth
                disable_http_challenge
              }
            }

            reverse_proxy ${upstream}
          '';
        };
      };
    };
  };
}
