{
  config,
  sigil,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.extra) ip url;
  inherit (lib.extra.cs.systemd) mkSetCredentialEncrypted;
  inherit (lib.meta) getExe;
  inherit (lib.extra.sigil) getULA;
in {
  services = {
    inngest = {
      enable = true;

      settings = {
        host = sigil.self |> getULA |> ip.toURIHost;
      };

      environment = let
        serverDomain = "inngest.intra.net.internal";
      in {
        INNGEST_BASE_URL = url.mkOrigin "https" serverDomain null;
        INNGEST_CONNECT_GATEWAY_URL = url.mkURL {
          scheme = "wss";
          host = serverDomain;
          path = ["v0" "connect"];
        };
      };
    };
  };

  systemd = {
    services = {
      inngest = {
        serviceConfig = {
          ExecStart = getExe (
            pkgs.custom.writeShell "inngest-start" {
              env = {
                INNGEST_SIGNING_KEY = {
                  cred = "signing-key";
                };
                INNGEST_EVENT_KEY = {
                  cred = "event-key";
                };
              };

              text = let
                cfg = config.services.inngest;
              in ''
                ${getExe cfg.package} start --config ${cfg.configFile}
              '';
            }
          );
          SetCredentialEncrypted = mkSetCredentialEncrypted {
            # tr -dc 'a-f0-9' < /dev/urandom | head -c 64 | systemd-creds encrypt --with-key=host --name=signing-key - -
            "signing-key" = ''
              Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAAD5UpwriL5Dn86sXkcAAAAAGIYOyzMkouM4Z6s
              H0x89RZEJl9ZjcbGJ1ISQTJlSl7Cfo6i6ZP23Ej/tuoP+5FAqNc+hqCy5bHBUxZmPzTS67/Vzh6RH2u
              sLZCGxqbr34qjBTh2SJJ2pE0zvLmIVh0wV2GalGKCdlwdiWkfYMuSSEg==
            '';
            # tr -dc 'a-f0-9' < /dev/urandom | head -c 64 | systemd-creds encrypt --with-key=host --name=event-key - -
            "event-key" = ''
              Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAACBqrwnx7yaLMJqSgUAAAAAsfFcZXcMG9NauiU
              OUAvjqhEpOeX3BfZJn2xhIrtUkfHdpmAWk8nOhOG99UspCN6K4+p7dduIbVQqnDd5W/HZQP7YHL486R
              j2g+VVLeDjrU47QaD7rKiNL8tYZ0aFV0YIL/PzSZEOtgzoLqZqz3Hfqg==
            '';
          };
        };
      };
    };
  };
}
