# SFTP
# ----
# Container part of the backup submodule's SFTP transport: `transport.sftp`
# on the container's targets, the repository and the account it is in.
{lib, ...}: let
  inherit (lib.options) mkOption;
  inherit (lib.types) attrsOf nullOr port str submodule;
in {
  # Extends the targets' transport: declared with a type alone, so the
  # declarations merge.
  options.persistence.backup = mkOption {
    type = attrsOf (submodule {
      options.transport = mkOption {
        type = submodule {
          options.sftp = mkOption {
            type = nullOr (submodule {
              options = {
                host = mkOption {
                  type = str;
                  example = "u542221-sub3.your-storagebox.de";
                  description = "The SFTP server to log in to.";
                };

                port = mkOption {
                  type = port;
                  default = 22;
                  example = 23;
                  description = "The SFTP server's port.";
                };

                hostKey = mkOption {
                  type = str;
                  example = "ssh-ed25519 AAAA…";
                  description = "The server's SSH host key, added to the host's known hosts.";
                };

                user = mkOption {
                  type = str;
                  example = "u542221-sub3";
                  description = "The container's account on the server.";
                };

                path = mkOption {
                  type = str;
                  example = "/home/backup";
                  description = "The repository on the account.";
                };

                key = mkOption {
                  type = str;
                  description = ''
                    The account's SSH private key, encrypted for the host under
                    the name `<user>@<host>`, the base64 lines only.
                  '';
                };
              };
            });
            default = null;
            description = "Reach the repository over SFTP.";
          };
        };
      };
    });
  };
}
