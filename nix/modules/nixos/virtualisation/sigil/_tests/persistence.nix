# SIGIL PERSISTENCE
# -----------------
# One host VM with two stores and two sigil containers, one persisting paths
# on them and one not. Covers:
#   - a file written in a persisted directory survives a restart of the
#     ephemeral container, and lies on the store under the container's MID
#   - an entry nested in another, on the other store, is mounted inside its
#     parent, its files on its own store
#   - mode and owner set inside survive the host's tmpfiles and a restart
#   - a container without entries gets neither binds nor directories
#
# The stores are plain directories: the module does not care what backs
# them. Read-only and file entries, ordering and the checks are covered by
# the evaluation check in `persistence-checks.nix`: this VM replaces the
# read-only binds, see below.
#
# Takes the extended `lib` (with `lib.extra`) and the flake's `self`, as the
# hosts get them.
{
  pkgs,
  lib,
  self,
}: let
  # Container identities: valid UUIDs, as sigil requires.
  mids = {
    keeper = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"; # persists paths
    plain = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"; # does not
  };

  group = "test";

  hostAddress = "fd00:1:2::1";

  stores = {
    state = "/state";
    blobs = "/blobs";
  };
in
  pkgs.testers.runNixOSTest {
    name = "sigil-persistence";

    node.specialArgs = {inherit lib self;};

    nodes = {
      host = {lib, ...}: {
        imports = [../default.nix];

        virtualisation.memorySize = 2048;

        networking = {
          useNetworkd = true;
          nftables.enable = true;
        };

        # sigil does not assign the host address; routes prefer it as source,
        # so it must exist.
        systemd.network.networks."05-lo" = {
          matchConfig.Name = "lo";
          address = ["127.0.0.1/8" "::1/128" "${hostAddress}/128"];
        };

        # The test VM's store is a shared filesystem without idmapped mounts;
        # the store is world-readable, so a plain bind serves the containers.
        # This replaces every read-only bind, the module's too.
        systemd.nspawn = lib.genAttrs (builtins.attrValues mids) (_: {
          settings.Files.BindReadOnly = lib.mkForce ["/nix/store"];
        });

        services.sigil = {
          enable = true;

          settings = {
            network = {
              ula.prefix = "fd00:1:2::/48";
              inherit hostAddress;
            };

            storage = {
              state.root = stores.state;
              blobs.root = stores.blobs;
            };

            containers.${group} = {
              ${mids.keeper} = {
                credential.enable = false;

                persistence.stores = {
                  state = [
                    {
                      path = "/var/lib/keep";
                      type = "directory";
                    }
                  ];

                  blobs = [
                    {
                      path = "/var/lib/keep/nested";
                      type = "directory";
                    }
                  ];
                };
              };

              ${mids.plain}.credential.enable = false;
            };
          };
        };
      };
    };

    testScript = ''
      import shlex

      keeper = "${mids.keeper}"
      plain = "${mids.plain}"


      def run(mid: str, script: str) -> str:
          """Runs a shell script inside the container, and returns its output."""
          script = f"export PATH=/run/current-system/sw/bin:$PATH; {script}"
          return host.succeed(f"systemd-run --machine={mid} --wait --pipe --quiet /bin/sh -c {shlex.quote(script)}")


      def ready(mid: str) -> None:
          host.wait_until_succeeds(f"systemctl --machine={mid} is-system-running | grep -Eq 'running|degraded'", timeout=180)


      def restart(mid: str) -> None:
          host.succeed(f"systemctl restart systemd-nspawn@{mid}.service")
          ready(mid)


      def on(store: str, mid: str, path: str) -> str:
          """Where a container's path lives on the host."""
          return f"{store}/var/lib/machines/{mid}{path}"


      start_all()

      for mid in (keeper, plain):
          host.wait_for_unit(f"systemd-nspawn@{mid}.service")
          ready(mid)

      with subtest("a file in a persisted directory survives a restart, on its store"):
          run(keeper, "echo kept > /var/lib/keep/file")
          restart(keeper)
          seen = run(keeper, "cat /var/lib/keep/file").strip()
          assert seen == "kept", f"read {seen!r} after the restart"
          host.succeed(f"grep -qx kept {on('${stores.state}', keeper, '/var/lib/keep/file')}")

      with subtest("a nested entry on the other store is mounted inside its parent"):
          run(keeper, "echo nested > /var/lib/keep/nested/file")
          restart(keeper)
          seen = run(keeper, "cat /var/lib/keep/nested/file").strip()
          assert seen == "nested", f"read {seen!r} after the restart"
          host.succeed(f"grep -qx nested {on('${stores.blobs}', keeper, '/var/lib/keep/nested/file')}")
          host.fail(f"test -e {on('${stores.state}', keeper, '/var/lib/keep/nested/file')}")

      with subtest("mode and owner set inside survive tmpfiles and a restart"):
          run(keeper, "chown 1000:1000 /var/lib/keep && chmod 700 /var/lib/keep")
          host.succeed("systemd-tmpfiles --create")
          restart(keeper)
          seen = run(keeper, "stat -c '%a %u:%g' /var/lib/keep").strip()
          assert seen == "700 1000:1000", f"the directory is {seen!r}"

      with subtest("a container without entries gets neither binds nor directories"):
          host.fail(f"grep -E '^Bind' /etc/systemd/nspawn/{plain}.nspawn | grep -qE '${stores.state}|${stores.blobs}'")
          for store in ("${stores.state}", "${stores.blobs}"):
              host.fail(f"test -e {store}/var/lib/machines/{plain}")
    '';
  }
