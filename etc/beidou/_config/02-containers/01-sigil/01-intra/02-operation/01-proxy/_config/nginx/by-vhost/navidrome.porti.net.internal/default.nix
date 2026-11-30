{
  sigil,
  pkgs,
  lib,
  self,
  ...
}: let
  inherit (lib.extra) ip url;
  inherit (lib.extra.cs.systemd) credentialsDirectory mkSetCredentialEncrypted;
  inherit (lib.extra.sigil) getULA shortPathToContainers;
in let
  fischlContainers = shortPathToContainers self.nixosConfigurations.fischl.config;
in let
  extraConfig = ''
    access_log /var/log/nginx/navidrome.porti.net.internal.access.log analytics;
    error_log /var/log/nginx/navidrome.porti.net.internal.error.log;
  '';

  kTLS = true;

  onlySSL = true;

  serverName = "navidrome.porti.net.internal";

  sslCertificate = "${pkgs.certs}/etc/ssl/server/porti.net.internal/navidrome.porti.net.internal.pem";

  sslCertificateKey = "${credentialsDirectory "nginx"}/navidrome.porti.net.internal-key.pem";
in {
  systemd.services.nginx.serviceConfig = {
    SetCredentialEncrypted = mkSetCredentialEncrypted {
      # cat /tmp/navidrome.porti.net.internal-key.pem | systemd-creds encrypt --with-key=host --name=navidrome.porti.net.internal-key.pem - -
      "navidrome.porti.net.internal-key.pem" = ''
        Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAADtRuVBnICwDvL7E+4AAAAA2+Fhi27n4xl7YK5
        Bx9J0kwsaDM45CYE00VSbS656uAcVCfQVp/XLA6GHAKyvRxdoJyGGsK3Clm5Hj9eq5BEySiQVUh6/qB
        PQoogZ8yKbqObLkwX1N9xtPqBM2FkJDtcBlOXctt0pLgZ/QJtOuO9ANa3FjkDa5KfT5cdi2RsffLyql
        OZbdM6bCu9+krS3PKcFr98ECn6GtUT7clG0rZGnLI+v7QUDdukawZLLmHRlz02/2DoVI/BNJsNkCvef
        /XdAmn6dDMyE3Wfe6rJDbWpMbR4vQUycpg4wEoRTz3ufqi8hq33Jh2IXP238URi38X+hIeZ7TAnNy4y
        0UNkzKLb1vEjNlT/g1BQ4vjjxjds3BPrso8obKO7jJ+p8SqYeGYi9KmwkqygC+Wyd8NI=
      '';
    };
  };

  services.nginx.virtualHosts = {
    "navidrome.porti.net.internal" = {
      inherit extraConfig kTLS onlySSL serverName sslCertificate sslCertificateKey;

      listen = [
        {
          addr = sigil.self |> getULA |> ip.toURIHost;
          port = 443;
          ssl = true;
        }
      ];

      locations = {
        "/" = {
          extraConfig = ''
            proxy_buffering off;
          '';
          proxyPass = let
            target = fischlContainers.porti.d48613b3-adb4-41a6-9433-129b925a5a6b;
          in
            url.mkOrigin "http" (target |> getULA) 8080;
        };
      };
    };
  };
}
