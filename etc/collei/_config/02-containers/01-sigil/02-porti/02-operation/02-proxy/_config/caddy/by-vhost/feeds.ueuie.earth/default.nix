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
  beidouContainers = shortPathToContainers self.nixosConfigurations.beidou.config;
in let
  serverDomain = "feeds.ueuie.earth";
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
              target = beidouContainers.porti.a8b775b8-23ee-449c-af49-808d47c28308;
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
