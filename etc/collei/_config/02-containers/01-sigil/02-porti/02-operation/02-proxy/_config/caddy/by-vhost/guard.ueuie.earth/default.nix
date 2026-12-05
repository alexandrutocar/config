{
  config,
  sigil,
  self,
  lib,
  ...
}: let
  inherit (lib.extra) ip url;
  inherit (lib.extra.sigil) getULA shortPathToContainers;
in let
  fischlContainers = shortPathToContainers self.nixosConfigurations.fischl.config;
in let
  serverDomain = "guard.ueuie.earth";
  serverOrigin = url.mkOrigin "https" serverDomain null;
in {
  services.caddy = {
    virtualHosts = {
      ${serverOrigin} = {
        listenAddresses =
          (with sigil.self.addresses; [
            ipv4.address
            ipv6.gua
            ipv6.ula
          ])
          |> map ip.toCompressed;

        logFormat = ''
          output file ${config.services.caddy.logDir}/${serverDomain}.access.log
          format json
        '';

        extraConfig = let
          upstream = let
            target = fischlContainers.porti.c4a54e9b-fab6-4f57-ad12-3cfc34c950ab;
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
}
