{
  sigil,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.alias) radii;
  inherit (lib.extra) ip url;
  inherit (lib.extra.cs.systemd) credentialsDirectory mkSetCredentialEncrypted;
  inherit (lib.extra.sigil) getULA;
in {
  systemd = {
    services = {
      nginx = {
        serviceConfig = {
          SetCredentialEncrypted = mkSetCredentialEncrypted {
            # cat /tmp/proxy.intra.net.internal-key.pem | systemd-creds encrypt --with-key=host --name=proxy.intra.net.internal-key.pem - -
            "proxy.intra.net.internal-key.pem" = ''
              Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAABSaWgR9Yi2W1HAMPUAAAAAR7j1cA9af8ksTyW
              e5gQ9WkadbAgsaAPGO8iyJT6buOJLoYJGuE6wlM2CH+poXga4Y1tghVh3kFJEuXjnki7WcMu2ZkZFYJ
              j0Ck5tCx2d5BBD9QxyVHeKDY2/eD6w2kHa/7lXLf/bTGWUwkiBSFl451fM5DTxflgILXdVz+R3ZkkJP
              kLN1fKE2GCnb9o27HF6929a2vdF2VAquPAtIW+q77WPaadpLGUoAkeKOs424AOw+hDb+frrXwjhOwpx
              Rry42QpHXpN9eT1X9gzgNCGSPCu7RDwTlnmUkT6wZU3UHb+SaNq4EGRHIEc/FiGY/kxGFLmDh/AFx4r
              yvVWmHGVEwc24Fc9aOvX/oSZJg6tC8wOrVM7kkXizH4W7+KZLUCplcEChSthN41vqKYw=
            '';
          };
        };
      };
    };
  };

  services = {
    nginx = let
      serverName = "proxy.intra.net.internal";

      sslCertificate = "${pkgs.certs}/etc/ssl/server/intra.net.internal/proxy.intra.net.internal.pem";

      sslCertificateKey = "${credentialsDirectory "nginx"}/proxy.intra.net.internal-key.pem";
    in {
      streamConfig = let
        target = sigil.containers.intra.b6cab864-64cc-454d-8647-30348af279da;
      in ''
        upstream uni_proxy {
          server ${url.mkInterface (target |> getULA) 8888};
        }

        server {
          listen 8443 ssl default_server;

          listen ${url.mkInterface (sigil.self |> getULA) 8443} ssl default_server;

          allow ${radii.site.albedo.hostAddress |> ip.toCIDR};
          deny all;

          ssl_certificate_key ${sslCertificateKey};
          ssl_certificate     ${sslCertificate};

          ssl_conf_command Options KTLS;

          return "";
        }

        server {
          listen 8443 ssl;
          listen ${url.mkInterface (sigil.self |> getULA) 8443} ssl;
          server_name ${serverName};

          ssl_certificate_key ${sslCertificateKey};
          ssl_certificate     ${sslCertificate};
          ssl_protocols TLSv1.2 TLSv1.3;

          ssl_conf_command Options KTLS;

          proxy_bind [${sigil.self |> getULA |> ip.toCompressed}];
          proxy_pass uni_proxy;
        }
      '';

      virtualHosts = let
        extraConfig = ''
          access_log /var/log/nginx/${serverName}.access.log analytics;
          error_log /var/log/nginx/${serverName}.error.log;
        '';

        kTLS = true;

        onlySSL = true;
      in {
        ${serverName} = {
          inherit extraConfig kTLS onlySSL serverName sslCertificate sslCertificateKey;

          listen = [
            {
              addr = sigil.self |> getULA |> ip.toURIHost;
              port = 443;
              ssl = true;
            }
          ];

          locations = {
            "= /proxy.pac" = let
              pac = pkgs.writeText "proxy.pac" ''
                function FindProxyForURL(url, host) {
                  if (dnsDomainIs(host, ".uni-bonn.de") || host === "altklausuren.fachschaft.info") return "HTTPS ${serverName}:8443";
                  return "DIRECT";
                }
              '';
            in {
              alias = pac;
              tryFiles = "$uri =404";
              extraConfig = ''
                default_type application/x-ns-proxy-autoconfig;
              '';
            };
          };
        };
      };
    };
  };
}
