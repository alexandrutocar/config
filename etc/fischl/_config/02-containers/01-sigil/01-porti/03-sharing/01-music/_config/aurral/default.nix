{
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.extra.cs.systemd) mkSetCredentialEncrypted;
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkForce;
in let
  provider = {
    name = "Guard";

    client = {
      id = "9644ca8f-9e25-48b9-97a7-27142f1337d4";

      secret = {
        name = "oauth2-guard-client-secret";
      };
    };

    issuer = "https://guard.ueuie.earth";

    groups = {
      admin = "aurral_admin";
    };
  };
in {
  services = {
    aurral = {
      enable = true;

      port = 8080;

      environment = let
        AURRAL_PUBLIC_URL = "https://music.ueuie.earth";
      in {
        inherit AURRAL_PUBLIC_URL;

        # Mounts and Permissions
        # ----------------------
        LIBRARY_FOLDER = "/var/lib/aurral/library";

        # Authentication
        # --------------
        OIDC_ENABLED = "true";
        OIDC_ONLY = "true";

        OIDC_REDIRECT_URI = "${AURRAL_PUBLIC_URL}/sso/callback";
        OIDC_CLIENT_ID = provider.client.id;
        OIDC_ISSUER = provider.issuer;
        OIDC_LOGOUT_URL = "${provider.issuer}/api/oidc/end-session";
        OIDC_GROUPS_CLAIM = "groups";
        OIDC_ADMIN_GROUPS = provider.groups.admin;
      };
    };
  };

  systemd = {
    services = {
      aurral = {
        serviceConfig = {
          # ────────────────────────────────────────────────────────────────────────
          # NOTE: Same command as the module, with OIDC_CLIENT_SECRET loaded from
          #       the credential.
          # ────────────────────────────────────────────────────────────────────────
          ExecStart = mkForce (
            getExe (pkgs.custom.writeShell "aurral-start" {
              env = {
                OIDC_CLIENT_SECRET = {
                  cred = provider.client.secret.name;
                };
              };
              text = ''
                exec ${getExe pkgs.catatonit} -- ${getExe config.services.aurral.package}
              '';
              options = [
                "pipefail"
              ];
            })
          );

          SetCredentialEncrypted = mkSetCredentialEncrypted {
            # echo -n '<secret>' | systemd-creds encrypt --with-key=host --name=oauth2-guard-client-secret - -
            ${provider.client.secret.name} = ''
              Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAADSFDRRB1Y8p+GVYlkAAAAAjgelpvRrZPziHkv
              hV2wQggZ4ljRvdWmfky6uY1Id7egj4NweJzXY76K5mqyX3M1iISmNpNRPf80mA8vR63Lbbv3B71Pxq4
              4RIaliAwmoYhoiQBgBz57wculrLddP2Afa
            '';
          };
        };
      };
    };
  };
}
