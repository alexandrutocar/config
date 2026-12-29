{
  sigil,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.extra) ip url;
  inherit (lib.extra.cs.systemd) credentialsDirectory mkSetCredentialEncrypted;
  inherit (lib.extra.sigil) getULA;
in let
  extraConfig = ''
    access_log /var/log/nginx/${serverName}.access.log analytics;
    error_log /var/log/nginx/${serverName}.error.log;
  '';

  kTLS = true;

  onlySSL = true;

  serverName = "inngest.intra.net.internal";

  sslCertificate = "${pkgs.certs}/etc/ssl/server/intra.net.internal/inngest.intra.net.internal.pem";

  sslCertificateKey = "${credentialsDirectory "nginx"}/inngest.intra.net.internal-key.pem";
in {
  systemd.services.nginx.serviceConfig = {
    SetCredentialEncrypted = mkSetCredentialEncrypted {
      # cat /tmp/inngest.intra.net.internal-key.pem | systemd-creds encrypt --with-key=host --name=inngest.intra.net.internal-key.pem - -
      "inngest.intra.net.internal-key.pem" = ''
        Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAABsLOVVXUY0Gruf7JkAAAAAD/puJusruoHHm4K
        Zrt1mRyhxdtBVLkBz3kWfMSzvFYu5ebjFjt+GpUoUTA6lmFWkAI/3UAddpsu0+iEDGxIVOsGAKW6COJ
        ujwaP1uUUCcO9BRovAO6aijSpm/eWeb12KvlqQjm1cn4+keN1S5fdKGquBCQepqOSDJo0usJBRjI+MU
        b8QpXinCywmpAKaEEFrHu6G7yRUllOK9d1RgynuR0akkb9DAsmv4K8yE9h2T9ci7Dh7qL9oTKaG++2Q
        2n3kPrT7W6nmRPp7BCIGEsE/60+WUSpsEt0lHKvl56BBWnMIvT6ZigELimyavmQopwroD8t2hdnhTUT
        KyqchIfnMSyd+alkYk0ZLWIGln/qYdxS4aMKI/Kn+XYHMc+NVrwto8Izvct0j3k1UJyg=
      '';
    };
  };

  services.nginx.virtualHosts = {
    ${serverName} = {
      inherit extraConfig kTLS onlySSL serverName sslCertificate sslCertificateKey;

      listen = [
        {
          addr = sigil.self |> getULA |> ip.toURIHost;
          port = 443;
          ssl = true;
        }
        {
          addr = sigil.self |> getULA |> ip.toURIHost;
          port = 8289;
          ssl = true;
        }
      ];

      locations = let
        target = sigil.containers.intra.c470d575-3b3e-4ac9-8ffd-dd56e196f660;
        proxy = port: {
          proxyPass = url.mkOrigin "http" (target |> getULA) port;
          proxyWebsockets = true;
          recommendedProxySettings = true;
        };
      in {
        "/" = proxy 8288;
        "= /v0/connect" = proxy 8289;
      };
    };
  };
}
