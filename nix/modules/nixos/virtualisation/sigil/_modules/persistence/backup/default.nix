# BACKUP
# ------
# Host part of persistence's backup submodule: the host's backup servers, one
# restic job per container and target its entries copy to, ZFS snapshots taken
# with the entries' units stopped, and the checks and 3-2-1 warnings. How a
# job reaches its server is left to a transport, `./transports/<name>`.
{
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) attrNames listToAttrs nameValuePair optionalAttrs;
  inherit (lib.extra.cs.systemd) credentialsDirectory mkSetCredentialEncrypted;
  inherit (lib.extra.sigil) containerList;
  inherit (lib.lists) all concatMap elem filter head length optional optionals unique;
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkDefault mkIf mkMerge;
  inherit (lib.options) literalExpression mkOption;
  inherit (lib.strings) concatMapStringsSep concatStringsSep escapeShellArgs hasPrefix optionalString splitString;
  inherit (lib.types) attrsOf deferredModule functionTo raw submodule;

  cfg = config.services.sigil;

  persistence = import ../lib.nix {inherit lib;};

  copiesOf = entry:
    if entry.copy or null == null
    then []
    else entry.copy;

  transports = attrNames cfg.backupTransports;

  # The transports a server or a target sets: exactly one, once checked.
  transportsOf = settings: filter (transport: settings.${transport} or null != null) transports;

  describe = names:
    if names == []
    then "no transport"
    else concatStringsSep ", " names;

  # Relative and normalized: no leading or trailing slash, no empty, "." or
  # ".." segments.
  isRelative = path:
    !(hasPrefix "/" path)
    && all (segment: !(elem segment ["" "." ".."])) (splitString "/" path);

  # One job per container and target its entries copy to, once the target,
  # its server and their transport agree; the checks report the rest.
  jobs =
    containerList config
    |> concatMap (container: let
      entries =
        persistence.entries cfg.settings.storage container
        |> filter (entry: entry.hostPath != null);
    in
      entries
      |> concatMap (entry: map (copy: copy.target) (copiesOf entry))
      |> unique
      |> filter (name: let
        account = container.persistence.backup.${name};
        server = cfg.settings.backups.${account.server};
      in
        container.persistence.backup ? ${name}
        && cfg.settings.backups ? ${account.server}
        && length (transportsOf server) == 1
        && transportsOf account == transportsOf server)
      |> map (name: let
        inherit (account) server;
        account = container.persistence.backup.${name};
        backup = cfg.settings.backups.${server};
        transport = head (transportsOf backup);

        job = "${container.mid}-${name}";
        serviceName = "restic-backups-${job}";
        snapshot = "sigil-${job}";
        staging = "/var/lib/sigil-backups/${job}";

        # How the job reaches its repository, from the transport.
        reach =
          {
            extraOptions = [];
            environment = {};
            credentials = {};
            knownHosts = null;
          }
          // cfg.backupTransports.${transport}.render {
            server = backup.${transport};
            target = account.${transport};
            credentials = credentialsDirectory serviceName;
          };

        # Each copy to this target, with its entry.
        copies =
          entries
          |> concatMap (entry:
            copiesOf entry
            |> filter (copy: copy.target == name)
            |> map (copy: {inherit entry copy;}));

        # Stopped around the snapshot, each once.
        units =
          copies
          |> map ({entry, ...}: entry.unit or null)
          |> filter (unit: unit != null)
          |> unique;

        datasetOf = entry: cfg.settings.storage.${entry.store}.zfsDataset;

        datasets =
          copies
          |> map ({entry, ...}: datasetOf entry)
          |> filter (dataset: dataset != null)
          |> unique;

        # Where restic reads an entry: from the snapshot when its store is
        # on ZFS, live otherwise. The snapshot's name is fixed, so the paths
        # are the same on every run and restic finds its parent snapshot.
        sourceOf = entry:
          if datasetOf entry != null
          then persistence.hostPath "${cfg.settings.storage.${entry.store}.root}/.zfs/snapshot/${snapshot}" container.mid entry.path
          else entry.hostPath;

        databases =
          copies
          |> concatMap ({
            entry,
            copy,
          }:
            map (database: {
              live = "${entry.hostPath}/${database}";
              source = "${sourceOf entry}/${database}";
              staged = "${staging}${entry.path}/${database}";
            })
            copy.specials.sqlite);
      in {
        inherit account backup container datasets job name reach server serviceName snapshot staging transport units;

        restic = {
          imports = [backup.restic account.restic];

          inherit (reach) repository extraOptions;

          initialize = mkDefault true;

          passwordFile = "${credentialsDirectory serviceName}/password";

          paths =
            (copies |> map ({entry, ...}: sourceOf entry) |> unique)
            ++ optional (databases != []) staging;

          exclude =
            copies
            |> concatMap ({
              entry,
              copy,
            }:
              map (path: "${sourceOf entry}/${path}") copy.exclude
              ++ concatMap (database: map (suffix: "${sourceOf entry}/${database}${suffix}") ["" "-wal" "-shm"]) copy.specials.sqlite);

          backupPrepareCommand = mkIf (databases != []) ''
            rm -rf ${staging}
            install -d -m 700 ${staging}
            ${concatMapStringsSep "\n" (database: ''
                install -d -m 700 "$(dirname ${database.staged})"
                ${getExe pkgs.sqlite} ${database.live} ".backup '${database.staged}'"
              '')
              databases}
          '';

          backupCleanupCommand = mkIf (databases != []) ''
            rm -rf ${staging}
          '';

          timerConfig = mkDefault {
            OnCalendar = "hourly";
            Persistent = true;
            RandomizedDelaySec = "5m";
          };
        };
      }));

  # Every entry, for the checks and warnings.
  entriesOf = container: persistence.entries cfg.settings.storage container;
in {
  options.services.sigil = {
    backupTransports = mkOption {
      type = attrsOf (submodule {
        options.render = mkOption {
          type = functionTo raw;
          description = ''
            How a job reaches its repository. Called with the server's and the
            target's settings for this transport and the job's credentials
            directory, `{ server, target, credentials }`, it returns:

            - `repository`: restic's repository string
            - `extraOptions`: restic's `-o` options (optional)
            - `environment`: added to the job's unit (optional)
            - `credentials`: name to encrypted blob, passed to the unit with
              `SetCredentialEncrypted` and found under `credentials` (optional)
            - `knownHosts`: `{ hostNames; publicKey; }` for SSH (optional)
          '';
        };
      });
      default = {};
      internal = true;
      description = ''
        The transports a backup server can be reached over, by name. Each
        transport also adds an option of that name to the servers and to the
        containers' targets.
      '';
    };

    settings.backups = mkOption {
      type = attrsOf (submodule {
        options = {
          restic = mkOption {
            type = deferredModule;
            default = {};
            example = literalExpression ''
              {
                pruneOpts = [ "--keep-hourly 48" "--keep-daily 14" "--keep-weekly 8" "--keep-monthly 24" "--keep-yearly 10" ];
              }
            '';
            description = ''
              Merged into every job on this server,
              `services.restic.backups.<mid>-<target>`. The submodule's own
              defaults (initialize, the hourly timer) use `mkDefault`.
            '';
          };

          service = mkOption {
            type = deferredModule;
            default = {};
            description = ''
              Merged into every job's unit,
              `systemd.services.restic-backups-<mid>-<target>`. Idle CPU and I/O
              scheduling are set with `mkDefault`.
            '';
          };
        };
      });
      default = {};
      description = ''
        The host's backup servers, each reached over exactly one transport,
        set by name: `sftp = { … }`. A container names one as the `server`
        of each of its targets, `persistence.backup.<target>`, with its own
        account, repository and restic job there.
      '';
    };
  };

  # The built-in transports.
  imports = [./transports/sftp];

  config = mkMerge [
    # Registration: never under mkIf.
    {
      services.sigil.containerModules = [./container.nix];
    }

    # Not under mkIf: a job's unit and restic settings take the backup's
    # and the container's own modules in `imports`, which a definition
    # wrapped in mkIf would turn into an option of that name.
    {
      services.restic.backups = optionalAttrs cfg.enable (
        jobs
        |> map (job: nameValuePair job.job job.restic)
        |> listToAttrs
      );

      systemd.services = optionalAttrs cfg.enable (
        (jobs
          |> map (job:
            nameValuePair job.serviceName {
              imports = [job.backup.service job.account.service];

              requires = optional (job.datasets != []) "sigil-backup-snapshot-${job.job}.service";
              after = optional (job.datasets != []) "sigil-backup-snapshot-${job.job}.service";

              inherit (job.reach) environment;

              serviceConfig = {
                SetCredentialEncrypted = mkSetCredentialEncrypted ({inherit (job.account) password;} // job.reach.credentials);

                CPUSchedulingPolicy = mkDefault "idle";
                IOSchedulingClass = mkDefault "idle";
              };
            })
          |> listToAttrs)
        # A snapshot of the job's datasets, taken with its entries' units
        # stopped, and destroyed once the job no longer needs it. On a store
        # without ZFS there is no snapshot, and nothing is stopped.
        // (jobs
          |> filter (job: job.datasets != [])
          |> map (job: let
            snapshots = map (dataset: "${dataset}@${job.snapshot}") job.datasets;
            inherit (job) units;
          in
            nameValuePair "sigil-backup-snapshot-${job.job}" {
              description = "ZFS snapshot for the backup ${job.job}";

              unitConfig.StopWhenUnneeded = true;

              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
              };

              path = [config.boot.zfs.package config.systemd.package];

              script = ''
                # A snapshot left by an interrupted run.
                for snapshot in ${escapeShellArgs snapshots}; do
                  if zfs list -H -o name "$snapshot" >/dev/null 2>&1; then
                    zfs destroy "$snapshot"
                  fi
                done

                ${optionalString (units != []) ''
                  start_units() {
                    systemctl --machine=${job.container.mid} start ${escapeShellArgs units}
                  }

                  if machinectl show ${job.container.mid} >/dev/null 2>&1; then
                    systemctl --machine=${job.container.mid} stop ${escapeShellArgs units}
                    trap start_units EXIT
                  fi
                ''}
                zfs snapshot ${escapeShellArgs snapshots}
              '';

              preStop = ''
                zfs destroy ${escapeShellArgs snapshots}
              '';
            })
          |> listToAttrs)
      );
    }

    (mkIf cfg.enable {
      assertions =
        # Each server is reached over exactly one transport.
        (attrNames cfg.settings.backups
          |> map (name: let
            used = transportsOf cfg.settings.backups.${name};
          in {
            assertion = length used == 1;
            message = "sigil: settings.backups.${name}: sets ${describe used}. Set exactly one of: ${concatStringsSep ", " transports}.";
          }))
        ++ (containerList config
          |> concatMap (container: let
            label = "sigil: ${container.group}/${container.mid}";
            servers = attrNames cfg.settings.backups;
            targets = attrNames container.persistence.backup;
            copies =
              entriesOf container
              |> concatMap (entry: map (copy: {inherit entry copy;}) (copiesOf entry));
          in
            # Each target is on a declared server, over the server's transport.
            (targets
              |> concatMap (name: let
                account = container.persistence.backup.${name};
                inherit (account) server;
                used = transportsOf cfg.settings.backups.${server};
              in
                [
                  {
                    assertion = elem server servers;
                    message = ''${label} persistence.backup.${name}: no such server "${server}". The host declares: ${concatStringsSep ", " servers}.'';
                  }
                ]
                ++ optionals (elem server servers && length used == 1) [
                  {
                    assertion = transportsOf account == used;
                    message = ''${label} persistence.backup.${name}: sets ${describe (transportsOf account)}, but its server "${server}" is reached over ${head used}. Set ${head used} alone.'';
                  }
                ]))
            # Each copy goes to a declared target.
            ++ (copies
              |> concatMap ({
                entry,
                copy,
              }: let
                where = ''${label} persistence.stores.${entry.store}."${entry.path}": copy to "${copy.target}"'';
              in
                [
                  {
                    assertion = elem copy.target targets;
                    message = "${where}: no such target. The container declares: ${concatStringsSep ", " targets}.";
                  }
                ]
                ++ map (path: {
                  assertion = isRelative path;
                  message = ''${where}: "${path}" is not a path relative to the entry.'';
                }) (copy.exclude ++ copy.specials.sqlite)))));

      # The 3-2-1 rule: an entry nobody decided on gets a warning.
      warnings =
        containerList config
        |> concatMap (container:
          entriesOf container
          |> filter (entry: entry.copy or null == null)
          |> map (entry: ''sigil: ${container.group}/${container.mid} persistence.stores.${entry.store}."${entry.path}" has no copy: it is not kept to the 3-2-1 rule, and its data cannot be guaranteed. Name its targets in copy, or set copy = [] if it needs none.''));

      # Host keys from the transports, one entry per server.
      programs.ssh.knownHosts =
        attrNames cfg.settings.backups
        |> map (name: {
          inherit name;
          keys =
            jobs
            |> filter (job: job.server == name && job.reach.knownHosts != null)
            |> map (job: job.reach.knownHosts);
        })
        |> filter ({keys, ...}: keys != [])
        |> map ({
          name,
          keys,
        }:
          nameValuePair "sigil-backup-${name}" {
            hostNames = keys |> concatMap (key: key.hostNames) |> unique;
            inherit (head keys) publicKey;
          })
        |> listToAttrs;
    })
  ];
}
