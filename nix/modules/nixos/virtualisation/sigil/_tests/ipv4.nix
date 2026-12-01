# SIGIL IPV4
# ----------
# One host VM running two sigil containers, one with IPv4 and one without,
# and an outside VM on the host's public IPv4 network. Covers:
#   - published TCP and UDP ports reach the container, which sees the
#     client's own address
#   - a port the rules allow but nobody published stays closed from outside
#   - the host reaches a container's IPv4 address, from its link-local end
#   - a container cannot send IPv4 it does not hold, with or without IPv4
#   - a container's IPv4 address from outside is dropped
#   - the host forwards no IPv4 but container traffic
#
# The sigil host is a QEMU VM, not an nspawn test container: sigil runs nspawn
# containers itself (user namespaces, idmapped store), which does not nest
# inside an nspawn test machine in the build sandbox.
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
    web = "44444444-4444-4444-8444-444444444444"; # IPv4, publishes TCP and UDP 443
    plain = "55555555-5555-4555-8555-555555555555"; # no IPv4
  };

  group = "test";

  # The host's public network: the host and the outside VM.
  public = {
    host = "192.0.2.1";
    outside = "192.0.2.2";
  };

  # Answers every TCP connection or UDP datagram on `port` with the
  # client's address, as the container sees it.
  #
  # UDP answers one datagram per run, restarted by systemd: with `fork`,
  # socat's parent only peeks at a datagram, and may fork a second child
  # for it before the first has read it, answering twice.
  peerEcho = protocol: port: {pkgs, ...}: {
    systemd.services."peer-echo-${protocol}-${toString port}" = {
      wantedBy = ["multi-user.target"];
      startLimitIntervalSec = 0;
      serviceConfig = {
        ExecStart = let
          listen =
            if protocol == "tcp"
            then "TCP4-LISTEN:${toString port},fork,reuseaddr"
            else "UDP4-RECVFROM:${toString port}";
        in "${pkgs.socat}/bin/socat ${listen} SYSTEM:'echo $$SOCAT_PEERADDR'";
        Restart = "always";
        RestartSec = "100ms";
      };
    };
  };
in
  pkgs.testers.runNixOSTest {
    name = "sigil-ipv4";

    node.specialArgs = {inherit lib self;};

    nodes = {
      host = {
        config,
        lib,
        pkgs,
        ...
      }: let
        containers = config.services.sigil.settings.containers.${group};
        hostAddress = "fd00:1:2::1";
      in {
        imports = [../default.nix];

        virtualisation = {
          vlans = [1];
          memorySize = 3072;
        };

        networking = {
          useNetworkd = true;
          nftables.enable = true;
          interfaces.eth1 = {
            ipv4.addresses = lib.mkForce [
              {
                address = public.host;
                prefixLength = 24;
              }
            ];
            ipv6.addresses = lib.mkForce [];
          };
        };

        # sigil does not assign the host address; routes prefer it as source,
        # so it must exist. Production hosts carry it on the overlay.
        systemd.network.networks."05-lo" = {
          matchConfig.Name = "lo";
          address = ["127.0.0.1/8" "::1/128" "${hostAddress}/128"];
        };

        # The test VM's store is a shared filesystem without idmapped mounts;
        # the store is world-readable, so a plain bind serves the containers.
        systemd.nspawn = lib.genAttrs (builtins.attrValues mids) (_: {
          settings.Files.BindReadOnly = lib.mkForce ["/nix/store"];
        });

        environment.systemPackages = [pkgs.socat];

        services.sigil = {
          enable = true;

          settings = {
            network = {
              ula.prefix = "fd00:1:2::/48";
              inherit hostAddress;

              ipv4 = {
                prefix = "100.65.0.0/16";
                publicAddress = public.host;
              };
            };

            containers.${group} = {
              ${mids.web} = {
                modules = [(peerEcho "tcp" 443) (peerEcho "udp" 443) (peerEcho "tcp" 8443)];

                addresses.ipv4.enable = true;

                # 8443 is allowed from anywhere, but not published.
                rules.networkTraffic.incoming = [
                  {
                    sourceAddresses = ["0.0.0.0/0"];
                    destinationAddresses = [containers.${mids.web}.addresses.ipv4.address];
                    allowedTraffic = [
                      {
                        protocol = "tcp";
                        ports = [443 8443];
                      }
                      {
                        protocol = "udp";
                        ports = [443];
                      }
                    ];
                  }
                ];

                publish = [
                  {
                    protocol = "tcp";
                    port = 443;
                  }
                  {
                    protocol = "udp";
                    port = 443;
                  }
                ];
              };

              ${mids.plain} = {};
            };
          };
        };
      };

      outside = {lib, ...}: {
        virtualisation.vlans = [1];

        networking.interfaces.eth1 = {
          ipv4.addresses = lib.mkForce [
            {
              address = public.outside;
              prefixLength = 24;
            }
          ];
          ipv6.addresses = lib.mkForce [];
        };

        environment.systemPackages = [pkgs.socat];
      };
    };

    testScript = {nodes, ...}: let
      inherit (lib.extra) ip;
      containers = nodes.host.services.sigil.settings.containers.${group};
    in ''
      import json

      web = "${mids.web}"
      plain = "${mids.plain}"

      web_ipv4 = "${ip.toCompressed containers.${mids.web}.addresses.ipv4.address}"
      public_host = "${public.host}"
      public_outside = "${public.outside}"


      def inside(mid: str, command: str) -> str:
          """Runs a host binary in the container's network namespace."""
          return f"nsenter --target $(machinectl show --property=Leader --value {mid}) --net -- {command}"


      def tcp(address: str, port: int, source: str = "") -> str:
          """Connects, and prints what the server answers: the client's address as it sees it."""
          bind = f",bind={source}" if source else ""
          return f"socat -t 3 -T 5 - TCP4:{address}:{port},connect-timeout=3{bind} </dev/null"


      def udp(address: str, port: int) -> str:
          return f"echo ping | socat -t 3 -T 5 - UDP4:{address}:{port}"


      def counter(name: str) -> int:
          listing = json.loads(host.succeed(f"nft --json list counter inet sigil {name}"))
          return next(item["counter"]["packets"] for item in listing["nftables"] if "counter" in item)


      def forged() -> int:
          """A forged source from a veth lands in either counter: they sit in chains of the same priority."""
          return counter("forged-on-veth") + counter("forged-container-address")


      start_all()

      for mid in (web, plain):
          host.wait_for_unit(f"systemd-nspawn@{mid}.service")
      outside.wait_for_unit("multi-user.target")

      with subtest("a published TCP port reaches the container, which sees the client's address"):
          seen = outside.wait_until_succeeds(tcp(public_host, 443), timeout=180).strip()
          assert seen == public_outside, f"the container saw {seen!r}"

      with subtest("a published UDP port reaches the container, which sees the client's address"):
          seen = outside.wait_until_succeeds(udp(public_host, 443), timeout=60).strip()
          assert seen == public_outside, f"the container saw {seen!r}"

      with subtest("a port the rules allow but nobody published stays closed from outside"):
          outside.fail(tcp(public_host, 8443))

      with subtest("the host reaches the container's IPv4 address from its link-local end"):
          seen = host.succeed(tcp(web_ipv4, 8443)).strip()
          assert seen == "169.254.0.1", f"the container saw {seen!r}"

      # The container without IPv4 sends IPv4 by hand: an address on lo, the
      # host's veth end as a static neighbour, and a route to the outside VM.
      veth = json.loads(host.succeed(f"ip --json link show dev ve-{plain}"))[0]
      host.succeed(inside(plain, f"ip neighbour replace 169.254.0.1 lladdr {veth['address']} dev host0 nud permanent"))

      with subtest("a container without IPv4 cannot send IPv4"):
          before = forged()
          host.succeed(inside(plain, "ip address add 100.65.1.1/32 dev lo"))
          host.succeed(inside(plain, f"ip route replace {public_outside}/32 via 169.254.0.1 dev host0 onlink src 100.65.1.1"))
          host.fail(inside(plain, f"ping -c 1 -W 2 {public_outside}"))
          assert forged() > before, "the forged packets were not counted"

      with subtest("a container cannot send with another container's IPv4 address"):
          before = forged()
          host.succeed(inside(plain, f"ip address add {web_ipv4}/32 dev lo"))
          host.succeed(inside(plain, f"ip route replace {public_outside}/32 via 169.254.0.1 dev host0 onlink src {web_ipv4}"))
          host.fail(inside(plain, f"ping -c 1 -W 2 {public_outside}"))
          assert forged() > before, "the forged packets were not counted"
          host.succeed(inside(plain, f"ip route del {public_outside}/32"))
          host.succeed(inside(plain, f"ip address del {web_ipv4}/32 dev lo"))
          host.succeed(inside(plain, "ip address del 100.65.1.1/32 dev lo"))

      with subtest("a container's IPv4 address from outside is dropped"):
          before = counter("forged-container-address")
          outside.succeed(f"ip address add {web_ipv4}/32 dev eth1")
          outside.fail(tcp(public_host, 443, web_ipv4))
          outside.succeed(f"ip address del {web_ipv4}/32 dev eth1")
          assert counter("forged-container-address") > before, "the forged packets were not counted"

      with subtest("the host forwards no IPv4 but container traffic"):
          before = counter("foreign-ipv4")
          # A route on each side, so the packet reaches the host's forward hook.
          host.succeed(f"ip route add 203.0.113.0/24 via {public_outside}")
          outside.succeed(f"ip route add 203.0.113.0/24 via {public_host}")
          outside.fail("ping -c 1 -W 2 203.0.113.1")
          assert counter("foreign-ipv4") > before, "the forwarded packet was not counted"
    '';
  }
