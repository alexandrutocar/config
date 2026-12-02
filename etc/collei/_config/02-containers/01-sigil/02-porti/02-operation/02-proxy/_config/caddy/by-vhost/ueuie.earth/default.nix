{
  config,
  sigil,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.extra) ip url;
in let
  serverDomain = "ueuie.earth";
  serverOrigin = url.mkDefaultOrigin "https" serverDomain;
in let
  notesPackage = pkgs.notes.override {site = serverOrigin;};
in {
  services.caddy = {
    inherit (notesPackage.caddy) extraConfig;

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

        extraConfig = ''
          tls {
            issuer acme {
              email hostmaster@${serverDomain}
              disable_http_challenge
            }
          }

          import ${notesPackage.caddy.importBlock}

          header {
            Onion-Location http://mqlrkzhjt3yk27vtes7r5r3u4tczj6vxhckg3m7rhuvhyxm22hu325id.onion{path}
          }

          header {
            Strict-Transport-Security "max-age=31536000; includeSubDomains; preload"
            X-Content-Type-Options "nosniff"
            X-Frame-Options "DENY"
          }
        '';
      };
    };
  };
}
