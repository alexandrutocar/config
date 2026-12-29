{
  sigil,
  lib,
  ...
}: let
  inherit (lib.extra) url;
  inherit (lib.extra.cs.systemd) credentialsDirectory mkSetCredentialEncrypted;
  inherit (lib.extra.sigil) getULA;
in let
  provider = {
    name = "Guard";

    client = {
      id = "054ff24c-41e1-4216-919f-cee2895b520f";

      secret = {
        name = "oauth2-guard-client-secret";
      };
    };

    issuer = "https://guard.ueuie.earth";

    groups = {
      admin = "miniflux_admin";
    };
  };
in {
  services = {
    postgresqlBackup = {
      enable = true;
      databases = ["miniflux"];
      compression = "zstd";
    };

    miniflux = {
      enable = true;

      config = let
        BASE_URL = "https://feeds.ueuie.earth";
      in {
        inherit BASE_URL;

        LISTEN_ADDR = url.mkInterface (sigil.self |> getULA) 8080;

        # Authentication
        # --------------
        CREATE_ADMIN = false;
        DISABLE_LOCAL_AUTH = 1;

        OAUTH2_PROVIDER = "oidc";
        OAUTH2_OIDC_PROVIDER_NAME = provider.name;
        OAUTH2_OIDC_DISCOVERY_ENDPOINT = provider.issuer;
        OAUTH2_CLIENT_ID = provider.client.id;
        OAUTH2_CLIENT_SECRET_FILE = "${credentialsDirectory "miniflux"}/${provider.client.secret.name}";
        OAUTH2_REDIRECT_URL = "${BASE_URL}/oauth2/oidc/callback";
        OAUTH2_USER_CREATION = 1;

        OAUTH2_ADDITIONAL_SCOPES = "groups";
        OAUTH2_GROUP_CLAIM = "groups";
        OAUTH2_ADMIN_GROUP = provider.groups.admin;
      };
    };
  };

  systemd = {
    services = {
      postgresqlBackup-miniflux = {
        after = ["postgresql.target"];
      };

      miniflux = {
        serviceConfig = {
          SetCredentialEncrypted = mkSetCredentialEncrypted {
            # echo -n '<secret>' | systemd-creds encrypt --with-key=host --name=oauth2-guard-client-secret - -
            ${provider.client.secret.name} = ''
              Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAAAr8Fu9chKYN6UpdUwAAAAAD0Z3raeBzaGuGAs
              EmgY++yCDoR+PWCpIBz9k7+Cjsv9vLmS+Zs5rLTkwTQcGNPQp0/0pwe5LQkefwtWftYiW7KH158UUbW
              xtolSXdT8ZawwVQoiTPjjKtuc0sIrihqGU
            '';
          };
        };
      };
    };
  };
}
