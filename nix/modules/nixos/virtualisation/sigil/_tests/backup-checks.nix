# SIGIL BACKUP CHECKS
# -------------------
# An evaluation check of persistence's backup submodule. Covers:
#   - one restic job per container and target its entries copy to, on the
#     target's own account, with the server's and the target's restic
#     settings merged
#   - entries on a ZFS store are read from the job's snapshot, others live;
#     excludes and SQLite databases are left out, the databases staged
#   - the job waits for its snapshot, which stops the entries' units, each
#     once; a job without ZFS stores gets no snapshot
#   - the server's host key is known
#   - a second transport plugs in: a fixture registered by this check alone
#     gets its own job, repository, environment and credentials, and no host
#     key
#   - an entry without copy warns, one with `copy = []` does not
#   - a container without copies gets no job
#   - a copy to an undeclared target, a target on an undeclared server, a
#     target over another transport than its server's, a server with no or
#     two transports and a path that is not relative fail the build, naming
#     the server, or the container and entry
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
  inherit (lib.strings) concatMapStringsSep hasInfix hasPrefix;

  mids = {
    zfs = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"; # copies from ZFS and plain stores
    plain = "ffffffff-ffff-4fff-8fff-ffffffffffff"; # copies from a plain store only
    none = "abababab-abab-4bab-8bab-abababababab"; # copies nothing
  };

  group = "test";

  # A transport of the check's own, to show one plugs in: the servers get
  # `fixture.url`, the targets `fixture.bucket`.
  fixture = {lib, ...}: let
    inherit (lib.options) mkOption;
    inherit (lib.types) attrsOf nullOr str submodule;

    extend = options:
      mkOption {
        type = attrsOf (submodule {
          options.fixture = mkOption {
            type = nullOr (submodule {inherit options;});
            default = null;
          };
        });
      };
  in {
    options.services.sigil.settings.backups = extend {
      url = mkOption {type = str;};
    };

    config.services.sigil = {
      containerModules = [
        {
          options.persistence.backup = extend {
            bucket = mkOption {type = str;};
          };
        }
      ];

      backupTransports.fixture.render = {
        server,
        target,
        credentials,
      }: {
        repository = "fixture:${server.url}/${target.bucket}";
        environment.FIXTURE_KEY_FILE = "${credentials}/fixture";
        credentials.fixture = "not a credential";
      };
    };
  };

  # A host with a ZFS store, a plain store, one backup server and the given
  # modules.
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
                  blobs.root = "/blobs";
                };

                backups.box = {
                  sftp = {
                    host = "backup.example";
                    port = 23;
                    path = "/home/backup";
                    hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleExampleExampleExampleExampleExample";
                  };

                  restic.pruneOpts = ["--keep-daily 14"];
                };

                backups.depot.fixture.url = "https://depot.example";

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

  target = user: {
    server = "box";
    password = "not a credential";
    sftp = {
      inherit user;
      key = "not a credential";
    };
  };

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
          restic.extraBackupArgs = ["--limit-upload 1024"];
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
        remote = target "u2";

        depot = {
          server = "depot";
          password = "not a credential";
          fixture.bucket = "files";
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
        attic = target "u1" // {server = "nowhere";};

        crossed = {
          server = "box";
          password = "not a credential";
          fixture.bucket = "crossed";
        };
      };
    })

    {
      services.sigil.settings.backups = {
        empty = {};

        both = {
          fixture.url = "https://both.example";
          sftp = {
            host = "both.example";
            path = "/";
            hostKey = "ssh-ed25519 AAAA";
          };
        };
      };
    }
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

  # And of those about the servers.
  failedServers =
    bad.assertions
    |> filter (assertion: !assertion.assertion)
    |> map (assertion: assertion.message)
    |> filter (hasPrefix "sigil: settings.backups.");

  failed' = failedOf bad mids.zfs ++ failedServers;

  reports = infix: any (hasInfix infix) failed';

  warns = infix: any (hasInfix infix) good.warnings;

  cases = {
    "a job per container and target it copies to" =
      attrNames good.services.restic.backups == [(job mids.zfs) depotJob (job mids.plain)];

    "the job uses the target's account on the server" =
      (resticOf good mids.zfs).repository
      == "sftp:u1@backup.example:/home/backup"
      && (resticOf good mids.plain).repository == "sftp:u2@backup.example:/home/backup";

    "the server's and the target's restic settings merge" =
      (resticOf good mids.zfs).pruneOpts
      == ["--keep-daily 14"]
      && (resticOf good mids.zfs).extraBackupArgs == ["--limit-upload 1024"];

    "ZFS entries are read from the snapshot, others live, databases staged" =
      (resticOf good mids.zfs).paths
      == [
        (snapshotPath mids.zfs "/var/lib/app")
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
      hasInfix "systemctl --machine=${mids.zfs} stop 'app.service'\n" (snapshotScript mids.zfs)
      && hasInfix "zfs snapshot 'pool/state@sigil-${job mids.zfs}'" (snapshotScript mids.zfs);

    "a job without ZFS stores gets no snapshot" =
      !(good.systemd.services ? ${snapshotUnit mids.plain})
      && !(elem "${snapshotUnit mids.plain}.service" (serviceOf good mids.plain).requires);

    "the server's host key is known" =
      good.programs.ssh.knownHosts.sigil-backup-box.hostNames == ["[backup.example]:23"];

    "a second transport gets its own job, repository and credentials" =
      good.services.restic.backups.${depotJob}.repository
      == "fixture:https://depot.example/files"
      && good.systemd.services."restic-backups-${depotJob}".environment.FIXTURE_KEY_FILE
      == "/run/credentials/restic-backups-${depotJob}.service/fixture";

    "a transport without host keys adds none" =
      attrNames good.programs.ssh.knownHosts == ["sigil-backup-box"];

    "an entry without copy warns" =
      warns ''persistence.stores.state."/var/lib/undecided" has no copy'';

    "an entry with copy = [] does not warn" =
      !(warns ''"/var/cache/app" has no copy'') && !(warns ''"/var/cache/none" has no copy'');

    "a valid configuration passes the checks" =
      failedOf good mids.zfs == [] && failedOf good mids.plain == [];

    "a target over another transport than its server's fails, named" =
      reports ''persistence.backup.crossed: sets fixture, but its server "box" is reached over sftp'';

    "a server without a transport fails, named" =
      reports "settings.backups.empty: sets no transport";

    "a server with two transports fails, named" =
      reports "settings.backups.both: sets fixture, sftp";

    "a copy to an undeclared target fails, named" =
      reports ''persistence.stores.state."/var/lib/app": copy to "cold": no such target'';

    "a target on an undeclared server fails, named" =
      reports ''persistence.backup.attic: no such server "nowhere"'';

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
