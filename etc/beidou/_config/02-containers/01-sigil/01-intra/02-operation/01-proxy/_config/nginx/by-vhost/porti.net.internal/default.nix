{
  sigil,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.extra) ip;
  inherit (lib.extra.cs.systemd) credentialsDirectory mkSetCredentialEncrypted;
  inherit (lib.extra.sigil) getULA;
in let
  extraConfig = ''
    access_log /var/log/nginx/porti.net.internal.access.log analytics;
    error_log /var/log/nginx/porti.net.internal.error.log;
  '';

  kTLS = true;

  onlySSL = true;

  serverName = "porti.net.internal";

  sslCertificate = "${pkgs.certs}/etc/ssl/server/porti.net.internal.pem";

  sslCertificateKey = "${credentialsDirectory "nginx"}/porti.net.internal-key.pem";
in {
  systemd.services.nginx.serviceConfig = {
    SetCredentialEncrypted = mkSetCredentialEncrypted {
      # cat /tmp/porti.net.internal-key.pem | systemd-creds encrypt --with-key=host --name=porti.net.internal-key.pem - -
      "porti.net.internal-key.pem" = ''
        Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAAAuk4VHJ/2AadpG2N4AAAAANvwtsxdB5EcX/0j
        FDRhRO0ygyqU6pJ0E6wEbqLRytuzgFUsINEnySVJoI9ofEB+e3s0ZZKnDplB2ehMRvvSdFY6QTA6glz
        B+9D6tC24mh6vVHo5cNiRbfolH4LBovX+OmEK7TTXFrj2QQyj3IjMc/0WiKcH9jC59UbwM2TmmFEtty
        QIgytkTlRN2H9vbPgPiPMc9++9p/fxqXvdE9jGqrVSSSuQGMGIJXGfCvVaMhH4qhq7x0Aj4icqfnZRr
        R1wzs1OGLis3khB46BhEnqeuGXnl/zoU6mmAVsMRIwNi2DWVk4G198Ni4nOz9kbhp9L5YqqwH2QNbhH
        v5SVcfsUzKAoBscXEkfdYBWf0hO9af0r7hXxeQJttnUV1cmylDcqC8FRg
      '';
    };
  };

  services.nginx.virtualHosts = {
    "porti.net.internal" = {
      inherit extraConfig kTLS onlySSL serverName sslCertificate sslCertificateKey;

      listen = [
        {
          addr = sigil.self |> getULA |> ip.toURIHost;
          port = 443;
          ssl = true;
        }
      ];

      locations = {
        "= /.well-known/apple-device-configuration/porti.net.mobileconfig" = let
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
          profile.path = mobileConfig.generate "porti.net.mobileconfig" {
            PayloadType = "Configuration";
            PayloadUUID = "55dd90eb-ff3b-4e5b-9777-3e485b935126";

            PayloadDisplayName = "porti.net®";
            PayloadDescription = "Anker-Zertifikat";

            PayloadIdentifier = "com.porti.net.profile";
            PayloadOrganization = "Internes Netz";
            PayloadRemovalAllowed = true;

            PayloadVersion = 2;
            PayloadContent = [
              {
                PayloadType = "com.apple.security.pem";
                PayloadUUID = "ec8894c7-8013-4db4-9cae-cb40172477c1";

                PayloadDisplayName = "Anker-Zertifikat";
                PayloadDescription = "Konfiguriert den Anker-Zertifikat für ausgewählte Dienste im geteilten Netz.";

                PayloadIdentifier = "com.porti.net.ca.root";

                PayloadVersion = 1;

                # Payload Specific
                # ----------------
                PayloadContent = mkPlistData (toPayloadContent "${pkgs.certs}/etc/ssl/anchor/porti.net.pem");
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
