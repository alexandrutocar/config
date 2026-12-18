# SIGIL BACKUP CHECKS
# -------------------
# An evaluation check of persistence's backup submodule. Covers:
#   - one restic job per container and target its entries copy to, on the
#     target's own repository, with the target's settings merged in
#   - entries on a ZFS store are read from the job's snapshot, others live;
#     excludes and SQLite databases are left out, the databases staged
#   - the job waits for its snapshot, which stops the entries' units, each
#     once, snapshots all its datasets at once, mounts them on the host and
#     destroys them one by one; a job without ZFS stores gets no snapshot
#   - the job checks every path it reads last before restic runs, and fails
#     naming a missing one
#   - the target's host key is known
#   - a second transport plugs in: a fixture registered by this check alone
#     gets its own job, repository, environment and credentials, and no host
#     key
#   - an entry without copy warns, one with `copy = []` does not
#   - a job whose unit does not provide a credential it reads warns, naming
#     it; one that provides them all does not
#   - a container without copies gets no job
#   - a copy to an undeclared target, a target with no or two transports and
#     a path that is not relative fail the build, naming the container and
#     entry
#
# Nothing is built or backed up: the check reads options of evaluated hosts,
# and fails evaluation naming each failed case. The VM test with a restore
# follows separately.
#
# Takes the extended `lib` (with `lib.extra`) and the flake's `self`, as the
# hosts get them.
{
  pkgs,
  lib,
  self,
}: let
  inherit (lib.attrsets) attrNames filterAttrs;
  inherit (lib.lists) any elem filter;
  inherit (lib.strings) concatMapStringsSep escapeShellArgs hasInfix hasPrefix hasSuffix;

  mids = {
    zfs = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"; # copies from ZFS and plain stores
    plain = "ffffffff-ffff-4fff-8fff-ffffffffffff"; # copies from a plain store only
    none = "abababab-abab-4bab-8bab-abababababab"; # copies nothing
  };

  group = "test";

  # A transport of the check's own, to show one plugs in: the targets get
  # `transport.fixture = { url; bucket; }`.
  fixture = {
    config.services.sigil = {
      containerModules = [
        ({lib, ...}: let
          inherit (lib.options) mkOption;
          inherit (lib.types) attrsOf nullOr str submodule;
        in {
          options.persistence.backup = mkOption {
            type = attrsOf (submodule {
              options.transport = mkOption {
                type = submodule {
                  options.fixture = mkOption {
                    type = nullOr (submodule {
                      options = {
                        url = mkOption {type = str;};
                        bucket = mkOption {type = str;};
                      };
                    });
                    default = null;
                  };
                };
              };
            });
          };
        })
      ];

      backupTransports.fixture.render = {
        settings,
        credentials,
      }: {
        repository = "fixture:${settings.url}/${settings.bucket}";
        environment.FIXTURE_KEY_FILE = "${credentials}/fixture";
        credentials = ["fixture"];
      };
    };
  };

  # A host with a ZFS store, a plain store and the given modules.
  # Loads nixpkgs from `toString pkgs.path`, as the containers do.
  host = modules:
    (import "${toString pkgs.path}/nixos/lib/eval-config.nix" {
      inherit lib;
      system = null;
      specialArgs = {inherit self;};
      modules =
        [
          ../default.nix
          fixture
          {
            nixpkgs.pkgs = pkgs;

            system.stateVersion = lib.trivial.release;

            networking.nftables.enable = true;

            services.sigil = {
              enable = true;

              settings = {
                storage = {
                  state = {
                    root = "/state";
                    zfsDataset = "pool/state";
                  };
                  db = {
                    root = "/state/db";
                    zfsDataset = "pool/state/db";
                  };
                  blobs.root = "/blobs";
                };

                network = {
                  ula.prefix = "fd00:1:2::/48";
                  hostAddress = "fd00:1:2::1";
                };

                containers.${group} = {
                  ${mids.zfs}.credential.enable = false;
                  ${mids.plain}.credential.enable = false;
                  ${mids.none}.credential.enable = false;
                };
              };
            };
          }
        ]
        ++ modules;
    }).config;

  containerOf = mid: persistence: {
    services.sigil.settings.containers.${group}.${mid} = {inherit persistence;};
  };

  # An SFTP target whose unit provides the given credentials, set by hand
  # as on the hosts; plain SetCredential stands in for encrypted ones.
  targetWith = credentials: user: {
    transport.sftp = {
      host = "${user}.backup.example";
      port = 23;
      hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleExampleExampleExampleExampleExample";
      inherit user;
      path = "/home/backup";
    };

    service.serviceConfig.SetCredential = map (name: "${name}:not a credential") (credentials user);
  };

  target = targetWith (user: ["password" "${user}@${user}.backup.example"]);

  good = host [
    (containerOf mids.zfs {
      stores = {
        state = [
          {
            path = "/var/lib/app";
            type = "directory";
            unit = "app.service";
            copy = [
              {
                target = "remote";
                exclude = ["tmp"];
                specials.sqlite = ["app.db"];
              }
            ];
          }
          {
            path = "/var/lib/undecided";
            type = "directory";
          }
        ];

        db = [
          {
            path = "/var/lib/app/db";
            type = "directory";
            copy = [{target = "remote";}];
          }
        ];

        blobs = [
          {
            path = "/var/lib/app/media";
            type = "directory";
            unit = "app.service";
            copy = [{target = "remote";}];
          }
          {
            path = "/var/cache/app";
            type = "directory";
            copy = [];
          }
        ];
      };

      backup.remote =
        target "u1"
        // {
          settings = {
            pruneOpts = ["--keep-daily 14"];
            extraBackupArgs = ["--limit-upload 1024"];
          };
        };
    })

    (containerOf mids.plain {
      stores.blobs = [
        {
          path = "/var/lib/files";
          type = "directory";
          unit = "files.service";
          copy = [{target = "remote";} {target = "depot";}];
        }
      ];

      backup = {
        # Without its SSH key.
        remote = targetWith (_: ["password"]) "u2";

        depot = {
          service.serviceConfig.SetCredential = ["password:not a credential" "fixture:not a credential"];
          transport.fixture = {
            url = "https://depot.example";
            bucket = "files";
          };
        };
      };
    })

    (containerOf mids.none {
      stores.blobs = [
        {
          path = "/var/cache/none";
          type = "directory";
          copy = [];
        }
      ];
    })
  ];

  bad = host [
    (containerOf mids.zfs {
      stores.state = [
        {
          path = "/var/lib/app";
          type = "directory";
          copy = [
            {
              target = "cold";
              exclude = ["/absolute"];
            }
            {
              target = "attic";
              specials.sqlite = ["../outside.db"];
            }
          ];
        }
      ];

      backup = {
        attic = {};

        both =
          target "u1"
          // {
            transport = {
              inherit ((target "u1").transport) sftp;
              fixture = {
                url = "https://both.example";
                bucket = "both";
              };
            };
          };
      };
    })
  ];

  job = mid: "${mid}-remote";

  depotJob = "${mids.plain}-depot";

  resticOf = config: mid: config.services.restic.backups.${job mid};

  serviceOf = config: mid: config.systemd.services."restic-backups-${job mid}";

  snapshotUnit = mid: "sigil-backup-snapshot-${job mid}";

  snapshotScript = mid: good.systemd.services.${snapshotUnit mid}.script;

  snapshotPath = mid: path: "/state/.zfs/snapshot/sigil-${job mid}/var/lib/machines/${mid}${path}";

  # Messages of the failed assertions about a container.
  failedOf = config: mid:
    config.assertions
    |> filter (assertion: !assertion.assertion)
    |> map (assertion: assertion.message)
    |> filter (hasPrefix "sigil: ${group}/${mid} ");

  failed' = failedOf bad mids.zfs;

  reports = infix: any (hasInfix infix) failed';

  warns = infix: any (hasInfix infix) good.warnings;

  cases = {
    "a job per container and target it copies to" =
      attrNames good.services.restic.backups == [(job mids.zfs) depotJob (job mids.plain)];

    "the job uses the target's repository" =
      (resticOf good mids.zfs).repository
      == "sftp:u1@u1.backup.example:/home/backup"
      && (resticOf good mids.plain).repository == "sftp:u2@u2.backup.example:/home/backup";

    "the target's settings merge" =
      (resticOf good mids.zfs).pruneOpts
      == ["--keep-daily 14"]
      && (resticOf good mids.zfs).extraBackupArgs == ["--limit-upload 1024"];

    "ZFS entries are read from the snapshot, others live, databases staged" =
      (resticOf good mids.zfs).paths
      == [
        (snapshotPath mids.zfs "/var/lib/app")
        "/state/db/.zfs/snapshot/sigil-${job mids.zfs}/var/lib/machines/${mids.zfs}/var/lib/app/db"
        "/blobs/var/lib/machines/${mids.zfs}/var/lib/app/media"
        "/var/lib/sigil-backups/${job mids.zfs}"
      ];

    "excludes and databases are left out" =
      (resticOf good mids.zfs).exclude
      == [
        (snapshotPath mids.zfs "/var/lib/app/tmp")
        (snapshotPath mids.zfs "/var/lib/app/app.db")
        (snapshotPath mids.zfs "/var/lib/app/app.db-wal")
        (snapshotPath mids.zfs "/var/lib/app/app.db-shm")
      ];

    "databases are backed up online before restic runs" =
      hasInfix "/state/var/lib/machines/${mids.zfs}/var/lib/app/app.db \".backup '/var/lib/sigil-backups/${job mids.zfs}/var/lib/app/app.db'\""
      (resticOf good mids.zfs).backupPrepareCommand;

    "the job waits for its snapshot" =
      elem "${snapshotUnit mids.zfs}.service" (serviceOf good mids.zfs).requires
      && elem "${snapshotUnit mids.zfs}.service" (serviceOf good mids.zfs).after;

    "the snapshot stops the entries' unit once, around it" =
      hasInfix "systemctl --machine=${mids.zfs} stop ${escapeShellArgs ["app.service"]}\n" (snapshotScript mids.zfs)
      && hasInfix "zfs snapshot ${escapeShellArgs ["pool/state@sigil-${job mids.zfs}" "pool/state/db@sigil-${job mids.zfs}"]}\n" (snapshotScript mids.zfs);

    "the snapshots are destroyed one by one" =
      hasInfix "for snapshot in ${escapeShellArgs ["pool/state@sigil-${job mids.zfs}" "pool/state/db@sigil-${job mids.zfs}"]}; do" good.systemd.services.${snapshotUnit mids.zfs}.preStop
      && hasInfix "zfs destroy \"$snapshot\"" good.systemd.services.${snapshotUnit mids.zfs}.preStop
      && hasInfix "for snapshot in" (snapshotScript mids.zfs);

    "the snapshots are mounted on the host once taken" =
      hasInfix
      "zfs snapshot ${escapeShellArgs ["pool/state@sigil-${job mids.zfs}" "pool/state/db@sigil-${job mids.zfs}"]}\n"
      (snapshotScript mids.zfs)
      && hasInfix
      "for dir in ${escapeShellArgs [
        "/state/.zfs/snapshot/sigil-${job mids.zfs}"
        "/state/db/.zfs/snapshot/sigil-${job mids.zfs}"
      ]}; do"
      (snapshotScript mids.zfs);

    "the job fails on a missing path, after staging" =
      hasSuffix
      ''
        for path in ${escapeShellArgs (resticOf good mids.zfs).paths}; do
          if [ ! -e "$path" ]; then
            echo "sigil: $path is missing, not backing up" >&2
            missing=1
          fi
        done
        [ "$missing" = 0 ] || exit 1
      ''
      (serviceOf good mids.zfs).preStart;

    "a job without ZFS stores gets no snapshot" =
      !(good.systemd.services ? ${snapshotUnit mids.plain})
      && !(elem "${snapshotUnit mids.plain}.service" (serviceOf good mids.plain).requires);

    "the target's host key is known" =
      good.programs.ssh.knownHosts."sigil-backup-${job mids.zfs}".hostNames == ["[u1.backup.example]:23"];

    "a second transport gets its own job, repository and credentials" =
      good.services.restic.backups.${depotJob}.repository
      == "fixture:https://depot.example/files"
      && good.systemd.services."restic-backups-${depotJob}".environment.FIXTURE_KEY_FILE
      == "/run/credentials/restic-backups-${depotJob}.service/fixture";

    "a transport without host keys adds none" =
      !(good.programs.ssh.knownHosts ? "sigil-backup-${depotJob}");

    "a job whose unit lacks a credential warns, naming it" =
      warns "persistence.backup.remote: its job reads the credentials password, u2@u2.backup.example, but its unit provides no u2@u2.backup.example";

    "a job whose unit provides its credentials does not warn" =
      !(any (warning: hasInfix mids.zfs warning && hasInfix "provides no" warning) good.warnings)
      && !(warns "persistence.backup.depot: its job reads");

    "an entry without copy warns" =
      warns ''persistence.stores.state."/var/lib/undecided" has no copy'';

    "an entry with copy = [] does not warn" =
      !(warns ''"/var/cache/app" has no copy'') && !(warns ''"/var/cache/none" has no copy'');

    "a valid configuration passes the checks" =
      failedOf good mids.zfs == [] && failedOf good mids.plain == [];

    "a target without a transport fails, named" =
      reports "persistence.backup.attic.transport: sets no transport";

    "a target with two transports fails, named" =
      reports "persistence.backup.both.transport: sets fixture, sftp";

    "a copy to an undeclared target fails, named" =
      reports ''persistence.stores.state."/var/lib/app": copy to "cold": no such target'';

    "an absolute exclude fails, named" =
      reports ''copy to "cold": "/absolute" is not a path relative to the entry'';

    "a database outside the entry fails, named" =
      reports ''copy to "attic": "../outside.db" is not a path relative to the entry'';
  };

  failed = attrNames (filterAttrs (_: passed: !passed) cases);
in
  if failed == []
  then pkgs.runCommand "sigil-backup-checks" {} "touch $out"
  else throw "sigil backup: failed cases:\n${concatMapStringsSep "\n" (case: "  - ${case}") failed}\nassertions of the bad host:\n${concatMapStringsSep "\n" (message: "  - ${message}") failed'}"
