# SFTP
# ----
# Container part of the backup submodule's SFTP transport: `sftp` on the
# container's targets, its account on the server.
{lib, ...}: let
  inherit (lib.options) mkOption;
  inherit (lib.types) attrsOf nullOr str submodule;
in {
  # Extends the targets: declared with a type alone, so the declarations
  # merge.
  options.persistence.backup = mkOption {
    type = attrsOf (submodule {
      options.sftp = mkOption {
        type = nullOr (submodule {
          options = {
            user = mkOption {
              type = str;
              example = "u542221-sub3";
              description = "The container's account on the server.";
            };

            host = mkOption {
              type = nullOr str;
              default = null;
              example = "u542221-sub3.your-storagebox.de";
              description = "The host name to log in to, if not the server's own.";
            };

            path = mkOption {
              type = nullOr str;
              default = null;
              example = "/home/backup";
              description = "The repository on the account, if not the server's own.";
            };

            key = mkOption {
              type = str;
              description = ''
                The account's SSH private key, encrypted for the host under the
                name `<user>@<host>`, the base64 lines only.
              '';
            };
          };
        });
        default = null;
        description = "The container's account on a server reached over SFTP.";
      };
    });
  };
}
