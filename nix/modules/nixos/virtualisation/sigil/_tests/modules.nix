# SIGIL MODULES
# -------------
# An evaluation check of the standard sigil modules plug in through, with two
# fixture modules that never load on hosts. Covers:
#   - a container part adds an option to every container
#   - a container that uses it gets what the container part sets: an nspawn
#     flag, built from the host's configuration through `hostConfig`
#   - the host part turns it into host configuration: a file in /etc
#   - a container that does not use it stays as it was without the module
#   - two modules in different namespaces coexist
#
# Nothing is built: the check reads options of an evaluated host, and fails
# evaluation naming each failed case.
#
# Takes the extended `lib` (with `lib.extra`) and the flake's `self`, as the
# hosts get them.
{
  pkgs,
  lib,
  self,
}: let
  inherit (lib.attrsets) attrNames filterAttrs listToAttrs nameValuePair;
  inherit (lib.lists) elem filter;
  inherit (lib.strings) concatMapStringsSep replaceStrings toUpper;

  mids = {
    user = "66666666-6666-4666-8666-666666666666"; # uses fixture-a
    other = "77777777-7777-4777-8777-777777777777"; # uses neither
  };

  group = "test";

  hostName = "fixture-host";

  # The nspawn flag a fixture sets on a container that uses it.
  flagOf = name: "--setenv=SIGIL_${toUpper (replaceStrings ["-"] ["_"] name)}=${hostName}";

  # A sigil module as the standard has it: the host part registers the
  # container part unconditionally, and turns what containers set into host
  # configuration.
  fixture = name: let
    containerPart = {
      config,
      hostConfig,
      lib,
      ...
    }: {
      options.${name}.flag = lib.mkEnableOption "the ${name} fixture";

      config.nspawn.flags = lib.mkIf config.${name}.flag [
        "--setenv=SIGIL_${toUpper (replaceStrings ["-"] ["_"] name)}=${hostConfig.networking.hostName}"
      ];
    };
  in
    {
      config,
      lib,
      ...
    }: {
      config = lib.mkMerge [
        {services.sigil.containerModules = [containerPart];}

        (lib.mkIf config.services.sigil.enable {
          environment.etc =
            lib.extra.sigil.containerList config
            |> filter (container: container.${name}.flag)
            |> map (container: nameValuePair "sigil-${name}/${container.mid}" {text = container.mid;})
            |> listToAttrs;
        })
      ];
    };

  # A host with sigil, two containers and the given modules.
  host = modules:
    (import "${pkgs.path}/nixos/lib/eval-config.nix" {
      inherit lib;
      system = null;
      specialArgs = {inherit self;};
      modules =
        [
          ../default.nix
          {
            nixpkgs.pkgs = pkgs;

            networking = {
              inherit hostName;
              nftables.enable = true;
            };

            services.sigil = {
              enable = true;

              settings = {
                network = {
                  ula.prefix = "fd00:1:2::/48";
                  hostAddress = "fd00:1:2::1";
                };

                containers.${group} = {
                  ${mids.user} = {};
                  ${mids.other} = {};
                };
              };
            };
          }
        ]
        ++ modules;
    }).config;

  plain = host [];

  withFixtures = host [
    (fixture "fixture-a")
    (fixture "fixture-b")
    {services.sigil.settings.containers.${group}.${mids.user}.fixture-a.flag = true;}
  ];

  containersOf = config: config.services.sigil.settings.containers.${group};

  user = (containersOf withFixtures).${mids.user};
  other = (containersOf withFixtures).${mids.other};

  cases = {
    "the user gets the container part's flag, built from hostConfig" =
      elem (flagOf "fixture-a") user.nspawn.flags;

    "the host part writes a file for the user" =
      withFixtures.environment.etc ? "sigil-fixture-a/${mids.user}";

    "the other container has the same nspawn flags as without the modules" =
      other.nspawn.flags == (containersOf plain).${mids.other}.nspawn.flags;

    "the host part writes nothing for the other container" =
      !(withFixtures.environment.etc ? "sigil-fixture-a/${mids.other}");

    "both modules' options exist on every container, off by default" =
      !user.fixture-b.flag && !other.fixture-a.flag && !other.fixture-b.flag;
  };

  failed = attrNames (filterAttrs (_: passed: !passed) cases);
in
  if failed == []
  then pkgs.runCommand "sigil-modules" {} "touch $out"
  else throw "sigil modules: failed cases:\n${concatMapStringsSep "\n" (case: "  - ${case}") failed}"
