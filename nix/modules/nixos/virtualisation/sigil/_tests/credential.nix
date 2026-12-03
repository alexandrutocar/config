# SIGIL CREDENTIAL
# ----------------
# One host VM running two sigil containers, one with `credential.secret`
# and one without. Covers:
#   - the secret reaches the container as its credential secret, readable
#     by root alone
#   - a credential encrypted inside the container still decrypts after the
#     ephemeral container restarts
#   - with a secret in place, the installing unit leaves it alone
#   - a container without the option gets neither the credential nor the
#     unit
#
# The host creates the encrypted secret itself at boot, as a host's own
# key cannot be used in the build sandbox. A path outside the store works
# as well as a file in the repository.
#
# Takes the extended `lib` (with `lib.extra`) and the flake's `self`, as the
# hosts get them.
{
  pkgs,
  lib,
  self,
}: let
  inherit (lib.strings) replaceStrings;

  # Container identities: valid UUIDs, as sigil requires.
  mids = {
    keeper = "88888888-8888-4888-8888-888888888888"; # has credential.secret
    plain = "99999999-9999-4999-8999-999999999999"; # has not
  };

  group = "test";

  hostAddress = "fd00:1:2::1";

  # Where the host keeps the test secret, plain and encrypted.
  secret = {
    directory = "/var/lib/test-credential";
    plain = "${secret.directory}/credential.secret";
    encrypted = "${secret.directory}/credential.secret.encrypted";
  };
in
  pkgs.testers.runNixOSTest {
    name = "sigil-credential";

    node.specialArgs = {inherit lib self;};

    nodes = {
      host = {
        lib,
        pkgs,
        ...
      }: {
        imports = [../default.nix];

        virtualisation.memorySize = 2048;

        networking = {
          useNetworkd = true;
          nftables.enable = true;
        };

        systemd = {
          # sigil does not assign the host address; routes prefer it as source,
          # so it must exist.
          network.networks."05-lo" = {
            matchConfig.Name = "lo";
            address = ["127.0.0.1/8" "::1/128" "${hostAddress}/128"];
          };

          # The test VM's store is a shared filesystem without idmapped mounts.
          # The store is world-readable, so a plain bind serves the containers.
          nspawn = lib.genAttrs (builtins.attrValues mids) (_: {
            settings.Files.BindReadOnly = lib.mkForce ["/nix/store"];
          });

          # The keeper's secret, made the way the option's
          # description says, before its container starts.
          services.test-credential = {
            requiredBy = ["systemd-nspawn@${mids.keeper}.service"];
            before = ["systemd-nspawn@${mids.keeper}.service"];
            path = [pkgs.systemd pkgs.coreutils];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              UMask = "0077";
            };
            script = ''
              install -d -m 700 ${secret.directory}
              {
                systemd-id128 show ${replaceStrings ["-"] [""] mids.keeper} --app-specific=d3acecba-0dad-4cdf-b8c9-381528936c58 --value \
                  | tr a-f A-F | tr -d '\n' | basenc --base16 --decode
                head -c 4096 /dev/urandom
              } > ${secret.plain}
              systemd-creds encrypt --name=credential.secret --with-key=host ${secret.plain} ${secret.encrypted}
            '';
          };
        };

        services.sigil = {
          enable = true;

          settings = {
            network = {
              ula.prefix = "fd00:1:2::/48";
              inherit hostAddress;
            };

            containers.${group} = {
              ${mids.keeper}.credential.secret = secret.encrypted;

              ${mids.plain} = {};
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


      start_all()

      # The keeper's container needs its secret first.
      host.wait_for_unit("test-credential.service")

      for mid in (keeper, plain):
          host.wait_for_unit(f"systemd-nspawn@{mid}.service")
          ready(mid)

      with subtest("the secret reaches the container, readable by root alone"):
          mode = run(keeper, "stat -c '%a %U' /var/lib/systemd/credential.secret").strip()
          assert mode == "400 root", f"the secret is {mode!r}"
          inside = run(keeper, "sha256sum < /var/lib/systemd/credential.secret").split()[0]
          outside = host.succeed("sha256sum < ${secret.plain}").split()[0]
          assert inside == outside, "the container holds a different secret"

      with subtest("a credential encrypted inside the container decrypts after a restart"):
          blob = run(keeper, "echo probe | systemd-creds encrypt --with-key=host --name=probe - - | base64 -w0").strip()
          host.succeed(f"systemctl restart systemd-nspawn@{keeper}.service")
          ready(keeper)
          seen = run(keeper, f"echo {blob} | base64 -d | systemd-creds decrypt --name=probe - -").strip()
          assert seen == "probe", f"decrypted {seen!r}"

      with subtest("with a secret in place, the installing unit leaves it alone"):
          run(keeper, "systemctl start credential.secret.service")
          result = run(keeper, "systemctl show --property=ConditionResult --value credential.secret.service").strip()
          assert result == "no", f"the unit's condition was {result!r}"

      with subtest("a container without the option gets neither the credential nor the unit"):
          host.fail(f"systemctl cat systemd-nspawn@{plain}.service | grep -q LoadCredentialEncrypted")
          run(plain, "! systemctl cat credential.secret.service")
    '';
  }
