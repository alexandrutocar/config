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
        Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAAB8qSPeBgH0u0ax3NcAAAAAVMYRvwzntNCoy2Y
        R1utViMTzxxkrE8ByYSjz7dlElmb2nlHZGHWkvt7kOFqJY41zD6rtYtwxDbCOFQxnSmsrC3fop00b2Z
        1EHg5gCViyZCPcVYZyIWgJ3B8MhPMjhf9Kb3GHlRsDe3P0JpB0D/ZPZEe1BDx5lMg0mvBJ1B5w3x+0i
        TcD7kkgyca8P4eRI+eiaD8+MxF5wLV+3TnG4tegBDE6H1nUr3YzkXgpMPZNWYopdWcJdLWBgThtGZtm
        mlW287ze2o1K7/Ivs9dU2EY9JmCnajOQ3gXOiJx9Fn+dt59DFZECRrMyAJeyFk2M/oVpu44O6Wg/dFS
        FvOyMd3prF2U+8UMJeFaRxfkWk5Hw5j65bEsCShWqw4vuAKUQV8tDPGSTXrPXv4YOyt0=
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
