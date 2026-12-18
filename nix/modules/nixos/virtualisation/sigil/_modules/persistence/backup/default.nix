# BACKUP
# ------
# Host part of persistence's backup submodule: one restic job per container
# and target its entries copy to, ZFS snapshots taken with the entries' units
# stopped and mounted on the host, and the checks and 3-2-1 warnings. A job
# fails when a path it reads is missing, as restic would skip it and back up
# less. How a job reaches its server is left to a transport,
# `./transports/<name>`.
{
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) attrNames listToAttrs nameValuePair optionalAttrs;
  inherit (lib.extra.cs.systemd) credentialsDirectory;
  inherit (lib.extra.sigil) containerList;
  inherit (lib.lists) all concatMap elem filter head length optional unique;
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkAfter mkDefault mkIf mkMerge;
  inherit (lib.options) mkOption;
  inherit (lib.strings) concatMapStringsSep concatStringsSep escapeShellArgs hasInfix hasPrefix optionalString splitString;
  inherit (lib.types) attrsOf functionTo raw submodule;

  cfg = config.services.sigil;

  persistence = import ../lib.nix {inherit lib;};

  copiesOf = entry:
    if entry.copy or null == null
    then []
    else entry.copy;

  transports = attrNames cfg.backupTransports;

  # The transports a target sets: exactly one, once checked.
  transportsOf = target: filter (transport: target.transport.${transport} or null != null) transports;

  describe = names:
    if names == []
    then "no transport"
    else concatStringsSep ", " names;

  # Relative and normalized: no leading or trailing slash, no empty, "." or
  # ".." segments.
  isRelative = path:
    !(hasPrefix "/" path)
    && all (segment: !(elem segment ["" "." ".."])) (splitString "/" path);

  # One job per container and target its entries copy to, once the target
  # exists and sets one transport; the checks report the rest.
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
      |> filter (name:
        container.persistence.backup ? ${name}
        && length (transportsOf container.persistence.backup.${name}) == 1)
      |> map (name: let
        account = container.persistence.backup.${name};
        transport = head (transportsOf account);

        job = "${container.mid}-${name}";
        serviceName = "restic-backups-${job}";
        snapshot = "sigil-${job}";
        staging = "/var/lib/sigil-backups/${job}";

        # How the job reaches its repository, from the transport.
        reach =
          {
            extraOptions = [];
            environment = {};
            credentials = [];
            knownHosts = null;
          }
          // cfg.backupTransports.${transport}.render {
            settings = account.transport.${transport};
            credentials = credentialsDirectory serviceName;
          };

        # The credentials the job reads, by name. The module sets none: the
        # target's `service` provides them.
        credentials = ["password"] ++ reach.credentials;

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

        # The directory of each snapshot on the host, opened once by the
        # snapshot unit.
        snapshotDirs =
          copies
          |> filter ({entry, ...}: datasetOf entry != null)
          |> map ({entry, ...}: "${cfg.settings.storage.${entry.store}.root}/.zfs/snapshot/${snapshot}")
          |> unique;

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

        # What restic reads.
        paths =
          (copies |> map ({entry, ...}: sourceOf entry) |> unique)
          ++ optional (databases != []) staging;
      in {
        inherit account container credentials datasets job name paths reach serviceName snapshot snapshotDirs staging transport units;

        # A function: an attribute set given to a submodule option is
        # config only, and its `imports` would be taken for an option.
        restic = _: {
          imports = [account.settings];

          inherit (reach) repository extraOptions;

          initialize = mkDefault true;

          passwordFile = "${credentialsDirectory serviceName}/password";

          inherit paths;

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
            How a job reaches its repository. Called with the target's settings
            for this transport and the job's credentials directory,
            `{ settings, credentials }`, it returns:

            - `repository`: restic's repository string
            - `extraOptions`: restic's `-o` options (optional)
            - `environment`: added to the job's unit (optional)
            - `credentials`: the names of the credentials it reads from
              `credentials`; the target's `service` provides them (optional)
            - `knownHosts`: `{ hostNames; publicKey; }` for SSH (optional)
          '';
        };
      });
      default = {};
      internal = true;
      description = ''
        The transports a target's repository can be reached over, by name.
        Each transport also adds an option of that name to the targets'
        `transport`.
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

    # A job's restic settings and unit take the target's own modules in
    # `imports`. A submodule option reads an attribute set given to it as
    # config only, so both are given as functions, which are full modules.
    {
      services.restic.backups = optionalAttrs cfg.enable (
        jobs
        |> map (job: nameValuePair job.job job.restic)
        |> listToAttrs
      );

      systemd.services = optionalAttrs cfg.enable (
        (jobs
          |> map (job:
            nameValuePair job.serviceName (_: {
              imports = [job.account.service];

              requires = optional (job.datasets != []) "sigil-backup-snapshot-${job.job}.service";
              after = optional (job.datasets != []) "sigil-backup-snapshot-${job.job}.service";

              inherit (job.reach) environment;

              # Restic skips a path it cannot find and succeeds with a smaller
              # snapshot. Checked last, once the databases are staged.
              preStart = mkAfter ''
                missing=0
                for path in ${escapeShellArgs job.paths}; do
                  if [ ! -e "$path" ]; then
                    echo "sigil: $path is missing, not backing up" >&2
                    missing=1
                  fi
                done
                [ "$missing" = 0 ] || exit 1
              '';

              serviceConfig = {
                CPUSchedulingPolicy = mkDefault "idle";
                IOSchedulingClass = mkDefault "idle";
              };
            }))
          |> listToAttrs)
        # A snapshot of the job's datasets, taken with its entries' units
        # stopped, mounted on the host, and destroyed once the job no longer
        # needs it. On a store without ZFS there is no snapshot, and nothing
        # is stopped.
        // (jobs
          |> filter (job: job.datasets != [])
          |> map (job: let
            snapshots = map (dataset: "${dataset}@${job.snapshot}") job.datasets;
            inherit (job) units;

            # `zfs destroy` takes one snapshot at a time; one that is gone
            # already is skipped.
            destroy = ''
              for snapshot in ${escapeShellArgs snapshots}; do
                if zfs list -H -o name "$snapshot" >/dev/null 2>&1; then
                  zfs destroy "$snapshot"
                fi
              done
            '';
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
                ${destroy}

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

                # Mounted here, on the host: the job runs in a mount namespace
                # of its own (PrivateTmp), where opening a snapshot first can
                # fail, and its paths then look missing.
                for dir in ${escapeShellArgs job.snapshotDirs}; do
                  ls -A "$dir" >/dev/null
                done
              '';

              preStop = destroy;
            })
          |> listToAttrs)
      );
    }

    (mkIf cfg.enable {
      assertions =
        containerList config
        |> concatMap (container: let
          label = "sigil: ${container.group}/${container.mid}";
          targets = attrNames container.persistence.backup;
          copies =
            entriesOf container
            |> concatMap (entry: map (copy: {inherit entry copy;}) (copiesOf entry));
        in
          # Each target sets exactly one transport.
          (targets
            |> map (name: let
              used = transportsOf container.persistence.backup.${name};
            in {
              assertion = length used == 1;
              message = "${label} persistence.backup.${name}.transport: sets ${describe used}. Set exactly one of: ${concatStringsSep ", " transports}.";
            }))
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
              }) (copy.exclude ++ copy.specials.sqlite))));

      # The 3-2-1 rule: an entry nobody decided on gets a warning.
      warnings =
        (containerList config
          |> concatMap (container:
            entriesOf container
            |> filter (entry: entry.copy or null == null)
            |> map (entry: ''sigil: ${container.group}/${container.mid} persistence.stores.${entry.store}."${entry.path}" has no copy: it is not kept to the 3-2-1 rule, and its data cannot be guaranteed. Name its targets in copy, or set copy = [] if it needs none.'')))
        # A job whose unit does not provide a credential it reads would fail
        # at its first run. Credentials are set by hand, in the target's
        # `service`, so this only warns.
        ++ (jobs
          |> concatMap (job: let
            provided =
              ["SetCredential" "SetCredentialEncrypted" "LoadCredential" "LoadCredentialEncrypted"]
              |> map (setting: toString (config.systemd.services.${job.serviceName}.serviceConfig.${setting} or ""))
              |> concatStringsSep "\n";
            missing = filter (name: !(hasInfix "${name}:" provided)) job.credentials;
          in
            optional (missing != []) ''sigil: ${job.container.group}/${job.container.mid} persistence.backup.${job.name}: its job reads the credentials ${concatStringsSep ", " job.credentials}, but its unit provides no ${concatStringsSep ", " missing}. Set them in persistence.backup.${job.name}.service.serviceConfig, with mkSetCredentialEncrypted.''));

      # Host keys from the transports, one entry per job.
      programs.ssh.knownHosts =
        jobs
        |> filter (job: job.reach.knownHosts != null)
        |> map (job: nameValuePair "sigil-backup-${job.job}" job.reach.knownHosts)
        |> listToAttrs;
    })
  ];
}
