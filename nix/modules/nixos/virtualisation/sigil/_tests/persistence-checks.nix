# SIGIL PERSISTENCE CHECKS
# ------------------------
# An evaluation check of the persistence module, for what the VM test does not
# see. Covers:
#   - binds come out parents first, from `<root>/var/lib/machines/<mid><path>`,
#     read-only entries as read-only binds
#   - the host creates directory entries, not file entries
#   - the container's unit waits for the mounts its entries are on
#   - a container without entries gets no binds and no directories
#   - an undeclared store, a path that is not normalized and a path declared
#     twice, on one store or on two, fail the build, naming the container
#     and entry
#
# Nothing is built: the check reads options of evaluated hosts, and fails
# evaluation naming each failed case.
#
# Takes the extended `lib` (with `lib.extra`) and the flake's `self`, as the
# hosts get them.
{
  pkgs,
  lib,
  self,
}: let
  inherit (lib.attrsets) attrNames filterAttrs;
  inherit (lib.lists) all any filter;
  inherit (lib.strings) concatMapStringsSep hasInfix hasPrefix;

  mids = {
    user = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"; # persists paths
    other = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"; # does not
  };

  group = "test";

  # A host with two stores, two containers and the given modules. Some
  # checks read the containers' units, which take in the containers' own
  # evaluation. That one loads nixpkgs from `toString pkgs.path`, so the
  # host has to as well: "${pkgs.path}" copies nixpkgs into a store path of
  # its own, and the container gets its nixpkgs modules from both copies.
  host = modules:
    (import "${toString pkgs.path}/nixos/lib/eval-config.nix" {
      inherit lib;
      system = null;
      specialArgs = {inherit self;};
      modules =
        [
          ../default.nix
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
                  blobs = {
                    root = "/blobs";
                    zfsDataset = "pool/blobs";
                  };
                };

                network = {
                  ula.prefix = "fd00:1:2::/48";
                  hostAddress = "fd00:1:2::1";
                };

                containers.${group} = {
                  ${mids.user}.credential.enable = false;
                  ${mids.other}.credential.enable = false;
                };
              };
            };
          }
        ]
        ++ modules;
    }).config;

  persistenceOf = mid: persistence: {
    services.sigil.settings.containers.${group}.${mid}.persistence.stores = persistence;
  };

  directory = path: {
    inherit path;
    type = "directory";
  };

  good = host [
    (persistenceOf mids.user {
      state = [
        (directory "/var/lib/app")
        {
          path = "/etc/ssh/ssh_host_ed25519_key";
          type = "file";
          readOnly = true;
        }
      ];
      blobs = [
        (directory "/var/lib/app/media")
        (directory "/var/cache/app")
      ];
    })
  ];

  bad = host [
    (persistenceOf mids.user {
      cold = [(directory "/var/lib/cold")];
      state = [
        (directory "relative")
        (directory "/var/lib/app/")
        (directory "/var/lib/../etc")
        (directory "/twice")
        (directory "/again")
        (directory "/again")
      ];
      blobs = [(directory "/twice")];
    })
  ];

  on = store: mid: path: "/${store}/var/lib/machines/${mid}${path}";

  bind = store: mid: path: "${on store mid path}:${path}:idmap";

  filesOf = config: mid: config.services.sigil.settings.containers.${group}.${mid}.nspawn.settings.Files or {};

  tmpfilesOf = config: mid: config.systemd.tmpfiles.settings."10-sigil-persistence-${mid}" or {};

  # Messages of the failed assertions about a container's persistence.
  failedOf = config: mid:
    config.assertions
    |> filter (assertion: !assertion.assertion)
    |> map (assertion: assertion.message)
    |> filter (hasPrefix "sigil: ${group}/${mid} persistence");

  failed' = failedOf bad mids.user;

  reports = infix: any (hasInfix infix) failed';

  cases = {
    "binds come out parents first, each from its store" =
      (filesOf good mids.user).Bind
      == [
        (bind "blobs" mids.user "/var/cache/app")
        (bind "state" mids.user "/var/lib/app")
        (bind "blobs" mids.user "/var/lib/app/media")
      ];

    "read-only entries are read-only binds" =
      (filesOf good mids.user).BindReadOnly
      == [(bind "state" mids.user "/etc/ssh/ssh_host_ed25519_key")];

    # attrNames sorts, so by store first.
    "the host creates the directory entries" =
      attrNames (tmpfilesOf good mids.user)
      == [
        (on "blobs" mids.user "/var/cache/app")
        (on "blobs" mids.user "/var/lib/app/media")
        (on "state" mids.user "/var/lib/app")
      ]
      && all (entry: entry ? d) (builtins.attrValues (tmpfilesOf good mids.user));

    "the host creates no file entries" =
      !((tmpfilesOf good mids.user) ? ${on "state" mids.user "/etc/ssh/ssh_host_ed25519_key"});

    "the unit waits for its entries' mounts" =
      all
      (path: builtins.elem path good.systemd.services."systemd-nspawn@${mids.user}".unitConfig.RequiresMountsFor)
      [(on "state" mids.user "/var/lib/app") (on "blobs" mids.user "/var/lib/app/media")];

    "a container without entries gets no binds" =
      !((filesOf good mids.other) ? Bind) && !((filesOf good mids.other) ? BindReadOnly);

    "a container without entries gets no directories" =
      tmpfilesOf good mids.other == {};

    "a valid configuration passes the checks" =
      failedOf good mids.user == [];

    "an undeclared store fails, named" =
      reports "persistence.stores.cold: no such store";

    "a relative path fails, named" =
      reports ''persistence.stores.state."relative": not an absolute'';

    "a trailing slash fails, named" =
      reports ''persistence.stores.state."/var/lib/app/": not an absolute'';

    "a .. segment fails, named" =
      reports ''persistence.stores.state."/var/lib/../etc": not an absolute'';

    "a path on two stores fails, named" =
      reports ''persistence.stores: "/twice" is declared 2 times, on blobs, state'';

    "a path twice on one store fails, named" =
      reports ''persistence.stores: "/again" is declared 2 times, on state, state'';
  };

  failed = attrNames (filterAttrs (_: passed: !passed) cases);
in
  if failed == []
  then pkgs.runCommand "sigil-persistence-checks" {} "touch $out"
  else throw "sigil persistence: failed cases:\n${concatMapStringsSep "\n" (case: "  - ${case}") failed}\npersistence assertions of the bad host:\n${concatMapStringsSep "\n" (message: "  - ${message}") failed'}"
