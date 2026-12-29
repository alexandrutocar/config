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
    access_log /var/log/nginx/intra.net.internal.access.log analytics;
    error_log /var/log/nginx/intra.net.internal.error.log;
  '';

  kTLS = true;

  onlySSL = true;

  serverName = "intra.net.internal";

  sslCertificate = "${pkgs.certs}/etc/ssl/server/intra.net.internal.pem";

  sslCertificateKey = "${credentialsDirectory "nginx"}/intra.net.internal-key.pem";
in {
  systemd.services.nginx.serviceConfig = {
    SetCredentialEncrypted = mkSetCredentialEncrypted {
      # cat /tmp/intra.net.internal-key.pem | systemd-creds encrypt --with-key=host --name=intra.net.internal-key.pem - -
      "intra.net.internal-key.pem" = ''
        Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAABCIIQJydYKpL+XaecAAAAA6SAom6f3HYitcwx
        lpxe8+kSeQwr7jLxMqoVNafgODejgeyB8U5S3WQFxnegRQlrTQ5/ze7I/dwQMI3BGb9jUvmut5gKG3M
        c0PkmIAxs7s1GfxYvYR16dbT5rwOpKXxD/f0k2FyJNc/S2mO5NHiDowbD1JgtT0d5JTQscolc3EQdx0
        1Iiz0nN9cK2yh9MxdldZPa7SUrTvwTWr9OMVgc6b2LklcvYuDbl95tn4tVLleirDoeUNqYbwqoqKaER
        3nNbAgR2zlA4gNLjvPK1nD0E/t3x397zB8XHKpbGSZjz4DIaquhutvu5lQi1c7Ezc6QhsaPDzmj82Ou
        9x5Rq/HejqITOpf9wzbZsWyzVfUJK5tEfEzWj5wA6pqwe3DH4S77NcrPa
      '';
    };
  };

  services.nginx.virtualHosts = {
    "_" = {
      inherit kTLS sslCertificate sslCertificateKey;

      default = true;

      rejectSSL = true;

      extraConfig = ''
        access_log /var/log/nginx/_.access.log analytics;
        error_log /var/log/nginx/_.error.log;
        return 421;
      '';

      listen = [
        {
          addr = sigil.self |> getULA |> ip.toURIHost;
          port = 443;
          ssl = true;
        }
      ];
    };

    "intra.net.internal" = {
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
            client_max_body_size 512M;
          '';

          proxyPass = let
            target = sigil.containers.intra.a8e714de-f158-49fc-958a-9176f25d2973;
          in
            url.mkOrigin "http" (target |> getULA) 8080;
        };
        "= /.well-known/apple-device-configuration/intra.net.mobileconfig" = let
          inherit (lib.generators) mkPlistData;
          mobileConfig = pkgs.formats.plist {};
        in let
          toPayloadContent = path: let
            nativeBuildInputs = with pkgs; [coreutils];
          in let
            toBase64 = path:
              pkgs.runCommand "${baseNameOf path}.b64" {
                inherit nativeBuildInputs;
              } ''
                base64 -i ${path} > $out
              '';
          in
            builtins.readFile (
              pkgs.runCommand (baseNameOf path) {
                inherit nativeBuildInputs;
              } ''
                fold -w 52 ${(toBase64 path)} > $out
              ''
            );
        in let
          profile.path = mobileConfig.generate "intra.net.mobileconfig" {
            PayloadType = "Configuration";
            PayloadUUID = "660b4c2b-8e90-4d67-967d-b18d33fe5ed4";

            PayloadDisplayName = "intra.net®";
            PayloadDescription = "Anker-Zertifikat";

            PayloadIdentifier = "com.intra.net.profile";
            PayloadOrganization = "Internes Netz";
            PayloadRemovalAllowed = true;

            PayloadVersion = 2;
            PayloadContent = [
              {
                PayloadType = "com.apple.security.pem";
                PayloadUUID = "f3dd6b94-4174-407e-8222-647228cb3a04";

                PayloadDisplayName = "Anker-Zertifikat";
                PayloadDescription = "Konfiguriert den Anker-Zertifikat für Dienste im internen Netz.";

                PayloadIdentifier = "com.intra.net.ca.root";

                PayloadVersion = 1;

                # Payload Specific
                # ----------------
                PayloadContent = mkPlistData (toPayloadContent "${pkgs.certs}/etc/ssl/anchor/intra.net.pem");
              }
            ];
          };
        in {
          alias = profile.path;
          tryFiles = "$uri =404";
          extraConfig = ''
            default_type application/x-apple-aspen-config;
          '';
        };
      };
    };
  };
}
