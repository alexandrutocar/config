# BACKUP
# ------
# Container part of persistence's backup submodule: `copy` on every
# persistence entry, naming the targets it goes to, and
# `persistence.backup.<target>`, the container's own account on one of the
# host's backup servers.
{lib, ...}: let
  inherit (lib.options) literalExpression mkOption;
  inherit (lib.types) attrsOf deferredModule listOf nullOr str submodule;
in {
  options.persistence = {
    # Extends persistence's entries: declared with a type alone, so the
    # declarations merge.
    stores = mkOption {
      type = attrsOf (listOf (submodule {
        options.copy = mkOption {
          type = nullOr (listOf (submodule {
            options = {
              target = mkOption {
                type = str;
                example = "remote";
                description = ''
                  The target the copy goes to, one of the container's
                  `persistence.backup`.
                '';
              };

              exclude = mkOption {
                type = listOf str;
                default = [];
                example = ["data/indexers" "data/tmp" "log"];
                description = ''
                  Paths inside the entry left out of the copy, relative to it.
                '';
              };

              specials = {
                sqlite = mkOption {
                  type = listOf str;
                  default = [];
                  example = ["pocket-id.db"];
                  description = ''
                    SQLite databases inside the entry, relative to it. Each is
                    copied with SQLite's online backup before restic runs, and
                    the live file, its `-wal` and `-shm` are left out. Needed
                    on a store without ZFS, where restic reads live files;
                    a ZFS snapshot holds the database consistently already.
                  '';
                };
              };
            };
          }));
          default = null;
          example = literalExpression ''[{ target = "remote"; exclude = [ "log" ]; }]'';
          description = ''
            The copies made of the entry, one per target it goes to. Left
            unset, the build warns: the entry is not kept to the 3-2-1 rule,
            and its data cannot be guaranteed. Set it to `[]` for an entry
            that needs no copy, a cache say.
          '';
        };
      }));
    };

    backup = mkOption {
      type = attrsOf (submodule {
        options = {
          server = mkOption {
            type = str;
            example = "storagebox";
            description = ''
              The backup server, one of the host's
              `services.sigil.settings.backups`: its address, port, host key
              and restic defaults.
            '';
          };

          sftp = {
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
          };

          credentials = {
            password = mkOption {
              type = str;
              description = ''
                The restic repository's password, encrypted for the host:
                `systemd-creds encrypt --pretty --name=password - -`, the
                base64 lines only.
              '';
            };

            sshKey = mkOption {
              type = str;
              description = ''
                The account's SSH private key, encrypted for the host under
                the name `<user>@<host>`, the base64 lines only.
              '';
            };
          };

          restic = mkOption {
            type = deferredModule;
            default = {};
            example = literalExpression ''{ extraBackupArgs = [ "--limit-upload 1024" ]; }'';
            description = ''
              Merged into the target's job,
              `services.restic.backups.<mid>-<target>`, after the server's own.
            '';
          };

          service = mkOption {
            type = deferredModule;
            default = {};
            description = ''
              Merged into the job's unit,
              `systemd.services.restic-backups-<mid>-<target>`.
            '';
          };
        };
      });
      default = {};
      description = ''
        The container's backup targets, by a name its entries use in `copy`:
        each an account on one of the host's backup servers, with its own
        repository and credentials, and its own restic job.
      '';
    };
  };
}
