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
#   - declared outgoing IPv6 and IPv4 pass, IPv4 masqueraded to the host's
#     address; undeclared ones are rejected at once and counted
#   - with enforcement off, undeclared IPv6 passes and is counted, while
#     undeclared IPv4 is still rejected
#   - an excluded destination is rejected although the rule covers
#     anywhere, and an exclusion narrows only its own family
#   - traffic to the other container or to the host, and replies from a
#     published port, are not decided by outgoing rules
#
# Outgoing IPv6 is enforced, except in the `counting` specialisation.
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
    network = "192.0.2.0/24";
    host = "192.0.2.1";
    outside = "192.0.2.2";
  };

  public6 = {
    host = "2001:db8:ff::1";
    outside = "2001:db8:ff::2";
  };

  hostAddress = "fd00:1:2::1";

  # Answers every TCP connection or UDP datagram on `port` with the
  # client's address, as the server sees it. A module for containers and
  # VMs alike. `tcp6` listens on IPv6 only, so it can share a port with
  # `tcp`.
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
          listen = {
            tcp = "TCP4-LISTEN:${toString port},fork,reuseaddr";
            tcp6 = "TCP6-LISTEN:${toString port},fork,reuseaddr,ipv6only=1";
            udp = "UDP4-RECVFROM:${toString port}";
          };
        in "${pkgs.socat}/bin/socat ${listen.${protocol}} SYSTEM:'echo $$SOCAT_PEERADDR'";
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
      in {
        # A service of the host itself, for containers to reach.
        imports = [../default.nix (peerEcho "tcp6" 9000)];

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
            ipv6.addresses = lib.mkForce [
              {
                address = public6.host;
                prefixLength = 64;
              }
            ];
          };
          firewall.allowedTCPPorts = [9000];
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
              enforceOutgoingRules = true;

              ipv4 = {
                prefix = "100.65.0.0/16";
                publicAddress = public.host;
              };
            };

            containers.${group} = {
              ${mids.web} = {
                modules = [(peerEcho "tcp" 443) (peerEcho "udp" 443) (peerEcho "tcp" 8443) (peerEcho "tcp6" 8080)];

                addresses.ipv4.enable = true;

                rules = {
                  networkTraffic = {
                    # 8443 is allowed from anywhere, but not published.
                    incoming = [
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
                      # The other container, over IPv6.
                      {
                        sourceAddresses = [containers.${mids.plain}.addresses.ipv6.ula];
                        destinationAddresses = [containers.${mids.web}.addresses.ipv6.ula];
                        allowedTraffic = [
                          {
                            protocol = "tcp";
                            ports = [8080];
                          }
                        ];
                      }
                    ];

                    # Port 80 on the outside VM, from all of web's addresses.
                    # Port 81 is undeclared. Port 82 anywhere but the outside
                    # VM's IPv4 network.
                    outgoing = [
                      {
                        destinationAddresses = [public.outside public6.outside];
                        allowedTraffic = [
                          {
                            protocol = "tcp";
                            ports = [80];
                          }
                        ];
                      }
                      {
                        excludedDestinationAddresses = [public.network];
                        destinationAddresses = ["0.0.0.0/0" "::/0"];
                        allowedTraffic = [
                          {
                            protocol = "tcp";
                            ports = [82];
                          }
                        ];
                      }
                    ];
                  };

                  publishedPorts = [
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
              };

              # No outgoing rules.
              ${mids.plain} = {};
            };
          };
        };

        # As above, with undeclared outgoing IPv6 only counted.
        specialisation.counting.configuration = {
          services.sigil.settings.network.enforceOutgoingRules = lib.mkForce false;
        };
      };

      outside = {lib, ...}: {
        # Port 80 is declared by web's outgoing rules, 81 is not, 82 is
        # except to this VM's IPv4 network.
        imports = lib.lists.concatMap (port: [(peerEcho "tcp" port) (peerEcho "tcp6" port)]) [80 81 82];

        virtualisation.vlans = [1];

        networking = {
          interfaces.eth1 = {
            ipv4.addresses = lib.mkForce [
              {
                address = public.outside;
                prefixLength = 24;
              }
            ];
            ipv6 = {
              addresses = lib.mkForce [
                {
                  address = public6.outside;
                  prefixLength = 64;
                }
              ];
              # The containers' unique local addresses, through the host.
              routes = [
                {
                  address = "fd00:1:2::";
                  prefixLength = 48;
                  via = public6.host;
                }
              ];
            };
          };
          firewall.allowedTCPPorts = [80 81 82];
        };

        environment.systemPackages = [pkgs.socat];
      };
    };

    testScript = {nodes, ...}: let
      inherit (lib.extra) ip;
      containers = nodes.host.services.sigil.settings.containers.${group};
    in ''
      import ipaddress
      import json

      web = "${mids.web}"
      plain = "${mids.plain}"

      web_ipv4 = "${ip.toCompressed containers.${mids.web}.addresses.ipv4.address}"
      web_ula = "${ip.toCompressed containers.${mids.web}.addresses.ipv6.ula}"
      plain_ula = "${ip.toCompressed containers.${mids.plain}.addresses.ipv6.ula}"
      host_address = "${hostAddress}"
      public_host = "${public.host}"
      public_outside = "${public.outside}"
      public6_outside = "${public6.outside}"


      def inside(mid: str, command: str) -> str:
          """Runs a host binary in the container's network namespace."""
          return f"nsenter --target $(machinectl show --property=Leader --value {mid}) --net -- {command}"


      def tcp(address: str, port: int, source: str = "") -> str:
          """Connects, and prints what the server answers: the client's address as it sees it."""
          bind = f",bind={source}" if source else ""
          if ":" in address:
              return f"socat -t 3 -T 5 - TCP6:[{address}]:{port},connect-timeout=3 </dev/null"
          return f"socat -t 3 -T 5 - TCP4:{address}:{port},connect-timeout=3{bind} </dev/null"


      def peer(output: str) -> str:
          """The address a server answered with, compressed: socat writes IPv6 in brackets."""
          return str(ipaddress.ip_address(output.strip().strip("[]")))


      def refused(machine, command: str) -> None:
          """Fails at once with a TCP reset, not a timeout."""
          output = machine.fail(f"{command} 2>&1")
          assert "Connection refused" in output, f"not refused: {output!r}"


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

      # OUTGOING RULES
      # The outside VM listens on ports 80 to 82 of both families, so a
      # refused connection was refused by the host.

      with subtest("a declared outgoing IPv6 connection passes"):
          seen = peer(host.wait_until_succeeds(inside(web, tcp(public6_outside, 80)), timeout=60))
          assert seen == web_ula, f"the outside VM saw {seen!r}"

      with subtest("an undeclared outgoing IPv6 connection is rejected at once and counted"):
          before = counter("undeclared-outgoing")
          refused(host, inside(web, tcp(public6_outside, 81)))
          assert counter("undeclared-outgoing") > before, "the rejected connection was not counted"

      with subtest("a declared outgoing IPv4 connection passes, masqueraded to the host's address"):
          seen = peer(host.succeed(inside(web, tcp(public_outside, 80))))
          assert seen == public_host, f"the outside VM saw {seen!r}"

      with subtest("an undeclared outgoing IPv4 connection is rejected at once and counted"):
          before = counter("undeclared-outgoing")
          refused(host, inside(web, tcp(public_outside, 81)))
          assert counter("undeclared-outgoing") > before, "the rejected connection was not counted"

      with subtest("an excluded destination is rejected although the rule covers anywhere"):
          before = counter("undeclared-outgoing")
          refused(host, inside(web, tcp(public_outside, 82)))
          assert counter("undeclared-outgoing") > before, "the rejected connection was not counted"

      with subtest("an exclusion narrows only its own family"):
          seen = peer(host.succeed(inside(web, tcp(public6_outside, 82))))
          assert seen == web_ula, f"the outside VM saw {seen!r}"

      # plain has no outgoing rules: under enforcement, anything they
      # decided would be rejected.

      with subtest("a connection to the other container is decided by its incoming rules"):
          seen = peer(host.succeed(inside(plain, tcp(web_ula, 8080))))
          assert seen == plain_ula, f"web saw {seen!r}"
          before = counter("undeclared-incoming")
          host.fail(inside(plain, tcp(web_ula, 8443)))
          assert counter("undeclared-incoming") > before, "the dropped connection was not counted"

      with subtest("a connection to the host is decided by its firewall"):
          seen = peer(host.succeed(inside(plain, tcp(host_address, 9000))))
          assert seen == plain_ula, f"the host saw {seen!r}"

      with subtest("replies from a published port leave without any outgoing rule"):
          seen = peer(outside.succeed(tcp(public_host, 443)))
          assert seen == public_outside, f"the container saw {seen!r}"

      host.succeed("/run/current-system/specialisation/counting/bin/switch-to-configuration test")

      with subtest("with enforcement off, an undeclared outgoing IPv6 connection passes and is counted"):
          before = counter("undeclared-outgoing")
          seen = peer(host.wait_until_succeeds(inside(web, tcp(public6_outside, 81)), timeout=120))
          assert seen == web_ula, f"the outside VM saw {seen!r}"
          assert counter("undeclared-outgoing") > before, "the connection was not counted"

      with subtest("with enforcement off, an undeclared outgoing IPv4 connection is still rejected"):
          refused(host, inside(web, tcp(public_outside, 81)))
    '';
  }
