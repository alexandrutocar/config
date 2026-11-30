{lib, ...}: let
  inherit (lib.extra.cs.systemd) credentialsDirectory mkSetCredentialEncrypted;
in let
  provider = {
    name = "Guard";

    client = {
      id = "81967b13-dddb-461b-b1aa-ae3e01b3618f";

      secret = {
        name = "oauth2-guard-client-secret";
      };
    };

    issuer = "https://guard.ueuie.earth";
  };
in {
  services.caddy = {
    securityConfig = ''
      oauth identity provider ${provider.name} {
        delay_start 3
        realm Guard
        driver generic
        client_id ${provider.client.id}
        client_secret {file.${credentialsDirectory "caddy"}/${provider.client.secret.name}}
        enable id token cookie id_token POCKETID_ID_TOKEN
        scopes openid email profile
        extract all from userinfo
        base_auth_url ${provider.issuer}
        metadata_url ${provider.issuer}/.well-known/openid-configuration
      }
    '';
  };

  systemd = {
    services = {
      caddy = {
        serviceConfig = {
          SetCredentialEncrypted = mkSetCredentialEncrypted {
            # echo -n '<secret>' | systemd-creds encrypt --with-key=host --name=oauth2-guard-client-secret - -
            ${provider.client.secret.name} = ''
              Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAAA9IEbrKLXVKqj3czMAAAAAuB+fLNSW/n1e+qV
              rnP035zq3BKw22f7UNiuaojMerPAKyouHvVsfQf6KshdBhvqrjJWo/fM5tkV+z/j+XgiU59kzqNXlbv
              sZ2cFOfHrLTPhMHxVH8lQ731vEqIoBLcCq                                       
            '';
          };
        };
      };
    };
  };
}
