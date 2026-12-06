# BACKUP
# ------
# Container part of persistence's backup submodule: `copy` on every
# persistence entry, naming the targets it goes to, and
# `persistence.backup.<target>`, the repositories they go to. Each transport
# adds its own settings to the targets' `transport`.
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
          transport = mkOption {
            type = submodule {};
            default = {};
            description = ''
              How the target's repository is reached: exactly one transport,
              set by name with all its settings, `sftp = { … }`. Each
              transport adds its own option here.
            '';
          };

          settings = mkOption {
            type = deferredModule;
            default = {};
            example = literalExpression ''
              {
                pruneOpts = [ "--keep-hourly 48" "--keep-daily 14" "--keep-weekly 8" "--keep-monthly 24" "--keep-yearly 10" ];
                extraBackupArgs = [ "--limit-upload 1024" ];
              }
            '';
            description = ''
              The job's restic settings, merged into
              `services.restic.backups.<mid>-<target>`: any option of NixOS's
              restic module. The submodule's own defaults (initialize, the
              hourly timer) use `mkDefault`.
            '';
          };

          service = mkOption {
            type = deferredModule;
            default = {};
            example = literalExpression ''
              {
                serviceConfig.SetCredentialEncrypted = mkSetCredentialEncrypted {
                  password = '''…''';
                  "u542221-sub3@u542221-sub3.your-storagebox.de" = '''…''';
                };
              }
            '';
            description = ''
              Merged into the job's unit,
              `systemd.services.restic-backups-<mid>-<target>`. Idle CPU and I/O
              scheduling are set with `mkDefault`.

              The job's credentials are set here, by hand, encrypted for the
              host: `password`, the repository's, and those its transport
              reads, such as the SFTP key under `<user>@<host>`. The module
              sets none, and warns about any the job reads but the unit does
              not provide.
            '';
          };
        };
      });
      default = {};
      description = ''
        The container's backup targets, by a name its entries use in `copy`:
        each a repository of its own, complete in itself, with its own restic
        job.
      '';
    };
  };
}
