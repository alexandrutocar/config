{lib, ...}: let
  inherit (lib.strings) concatStringsSep;
in {
  services = {
    forgejo = {
      settings = {
        "git.timeout" = {
          DEFAULT = 3600;
          MIGRATE = 7200;
          CLONE = 7200;
          PULL = 3600;
        };

        migrations = {
          # Remotes allowed for migrations and pull/push mirrors.
          ALLOWED_DOMAINS = ["github.com" "*.github.com" "codeberg.org" "gitlab.com" "code.forgejo.org"] |> concatStringsSep ",";

          # Migrating large repositories may fail on first attempt.
          MAX_ATTEMPTS = 3;
        };

        # Queries a DNS TXT record, which would bypass the proxy.
        "cron.update_checker" = {
          ENABLED = false;
        };
      };
    };
  };
}
