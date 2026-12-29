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
    client_max_body_size 0;
  '';

  kTLS = true;

  onlySSL = true;

  serverName = "ollama.intra.net.internal";

  sslCertificate = "${pkgs.certs}/etc/ssl/server/intra.net.internal/ollama.intra.net.internal.pem";

  sslCertificateKey = "${credentialsDirectory "nginx"}/ollama.intra.net.internal-key.pem";
in {
  systemd.services.nginx.serviceConfig = {
    SetCredentialEncrypted = mkSetCredentialEncrypted {
      # cat /tmp/ollama.intra.net.internal-key.pem | systemd-creds encrypt --with-key=host --name=ollama.intra.net.internal-key.pem - -
      "ollama.intra.net.internal-key.pem" = ''
        Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAABV2iHGc9UDiYNvbZYAAAAAH4zBijgnbC2DxY1
        mMlzc/FUMD96hLHlscnoGUAydb6H2uZOym7yfsurH4/GY/Il4LpyE/x27A+ijtYXc/nNdYx6RpIaxTr
        RCQfwoUxqjBSlA+rWoWwRQXqqzMBIbJbPQeIgFc1/wpOGcS/FkhMZU3CMlIaxNZDjsg17/NYQB80Ui2
        PLGKGNAMSx526wTCfQM9nYxEo2InvzmCpnAklRg2I4Gk3+eSapvpU28EParHxvlYgaseS7vCqD8MahP
        u7E+qlCbdF+qZG80epGnh0y8r3TWBKYFFetlhbPwy5wKs15N+gJit+hgTJLR3E3VMeL2SNyui8nLfzV
        k0/XVn77hH/xkpTNkkwB4GQu/pqTf7xmvxuM34ngGTytOFcYqz3JY0Yj8P71zfyh36YVzqSsED5MTKA
        oIMvRjt8oIW6QKTYBpaGsuCh/c9m3qBXptMKpZfJDtev4b3l7oGWayuGu/m0rOcb9cnNF5bp+TNJbkq
        f8pz1BfDKI2Ur8iDfI/HdfdBf/aPAPcPoflzplGBIo5LvinN+YPpHjlJ6Fc6GiSAeuHJNK0dddcNRHe
        /nDYRpAnbqcja6OeWaA=
      '';
    };
  };

  services.nginx.virtualHosts = {
    ${serverName} = {
      inherit extraConfig kTLS onlySSL serverName sslCertificate sslCertificateKey;

      listen = [
        {
          addr = sigil.self |> getULA |> ip.toURIHost;
          port = 11434;
          ssl = true;
        }
      ];

      locations = {
        "/" = {
          extraConfig = ''
            # ────────────────────────────────────────────────────────────────────────
            # NOTE: Tokens must reach the client immediately.
            # ────────────────────────────────────────────────────────────────────────
            proxy_buffering off;
            proxy_request_buffering off;
            proxy_cache off;
            gzip off;

            # ────────────────────────────────────────────────────────────────────────
            # NOTE: Cold start exceeds defaults.
            # ────────────────────────────────────────────────────────────────────────
            proxy_connect_timeout 60s;
            proxy_send_timeout 3600s;
            proxy_read_timeout 3600s;
            send_timeout 3600s;

            # ────────────────────────────────────────────────────────────────────────
            # NOTE: Do not replay a non-idempotent generation on another attempt.
            # ────────────────────────────────────────────────────────────────────────
            proxy_next_upstream off;
          '';

          proxyPass = let
            target = sigil.containers.intra.d86c8e1c-2bcd-4d2f-a3b2-7962afc28a51;
          in
            url.mkOrigin "http" (target |> getULA) 11434;
        };
      };
    };
  };
}
