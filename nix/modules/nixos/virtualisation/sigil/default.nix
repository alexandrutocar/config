{
  modulesPath,
  options,
  config,
  pkgs,
  lib,
  self,
  ...
} @ host: let
  globalConfig = config;
  cfg = config.services.sigil;
in let
  # LINK-LOCAL ADDRESSING
  # ---------------------
  # Every veth (host ve-* <-> container host0) is its own link, so the same
  # addresses repeat on each of them. Each end is the other's gateway.
  # Handed to the containers as `sigil.linkLocal`.
  linkLocal = {
    # Each veth is its own fe80::/64. Built from the link network, so each
    # address carries /64 and lies within fe80::/10.
    ipv6 = let
      on = lib.extra.ip.network.hostAddress (lib.extra.ip.network.fromCIDR 6 "fe80::/64");
    in {
      host = on "::1"; # ve-* end on the host
      container = on "::c"; # host0 end in the container
    };

    # Only on the veths of containers with IPv4. Single hosts (/32) within
    # 169.254.0.0/16: a shared /16 would put the same network on every veth.
    ipv4 = let
      on = hostPart:
        lib.extra.ip.address.singleHostRoute
        (lib.extra.ip.network.hostAddress (lib.extra.ip.network.fromCIDR 4 "169.254.0.0/16") hostPart);
    in {
      host = on "0.0.0.1"; # ve-* end on the host
      container = on "0.0.0.2"; # host0 end in the container
    };
  };

  # ADDRESS FAMILIES
  # ----------------
  # "ipv6" or "ipv4" for an address or network, as text or `lib.extra.ip`
  # data: only IPv6 has colons.
  ipFamily = value:
    if
      lib.strings.hasInfix ":" (
        if builtins.isString value
        then value
        else lib.extra.ip.toCIDR value
      )
    then "ipv6"
    else "ipv4";

  # The ICMP protocol of each family.
  icmpFamilies = {
    icmpv6 = "ipv6";
    icmp = "ipv4";
  };

  # TRAFFIC RULE RENDERING
  # ----------------------
  # A container's traffic rules in one direction as nftables rules: one
  # counted accept per allowed traffic of each rule and address family,
  # labelled with its place in the container's rules. A rule's sources and
  # destinations are paired by family. For incoming rules, the host's
  # forward chain and the container's own firewall use the same lines.
  ruleLines = direction: container: let
    inherit (lib.attrsets) attrValues;
    inherit (lib.extra) ip;
    inherit (lib.lists) concatLists concatMap elem filter imap0 optional optionals;
    inherit (lib.strings) concatStringsSep optionalString;

    # nft merges duplicate and overlapping elements of a set.
    setOf = elements: "{ ${concatStringsSep ", " elements} }";

    portText = port:
      if builtins.isAttrs port
      then "${toString port.from}-${toString port.to}"
      else toString port;

    # Per family: its nft keyword, the network that matches anything, and
    # a label suffix. IPv6 has none, so its lines read as before IPv4.
    families = {
      ipv6 = {
        keyword = "ip6";
        anywhere = "::/0";
        suffix = "";
      };
      ipv4 = {
        keyword = "ip";
        anywhere = "0.0.0.0/0";
        suffix = " ipv4";
      };
    };

    # The container's own side, as single hosts. Always matched, so it
    # keeps the line to its family.
    matchOwn = family: field: addresses: "${family.keyword} ${field} ${setOf (map ip.toCompressed addresses)} ";

    # The other side, as networks. A list holding the family's anywhere
    # matches anything, so it needs no match.
    matchOther = family: field: networks: let
      cidrs = map ip.toCIDR networks;
    in
      if elem family.anywhere cidrs
      then ""
      else "${family.keyword} ${field} ${setOf cidrs} ";

    # Outgoing rules without sources cover all of the container's
    # addresses.
    ownAddresses = let
      inherit (container.addresses.ipv6) ula gua extra;
      inherit (container.addresses.ipv4) address;
    in
      [ula]
      ++ optional (gua != null) gua
      ++ attrValues extra.ula
      ++ attrValues extra.gua
      ++ optional (address != null) address;

    # Networks excluded from the destinations, as a negated match. Only
    # outgoing rules have them; without any, a line reads as before.
    matchExcluded = family: field: networks:
      optionalString (networks != []) "${family.keyword} ${field} != ${setOf (map ip.toCIDR networks)} ";

    # Source match first, then destination match.
    match = {
      incoming = family: sources: destinations: matchOther family "saddr" sources + matchOwn family "daddr" destinations;
      outgoing = family: sources: destinations: matchOwn family "saddr" sources + matchOther family "daddr" destinations;
    };

    sourcesOf = rule:
      if rule.sourceAddresses == null
      then ownAddresses
      else rule.sourceAddresses;

    matchTraffic = traffic:
      if traffic.protocol == "icmpv6"
      then "meta l4proto ipv6-icmp"
      else if traffic.protocol == "icmp"
      then "meta l4proto icmp"
      else "${traffic.protocol} dport ${setOf (map portText traffic.ports)}";

    # ICMP belongs to one family; ports work in both.
    fits = name: traffic: (icmpFamilies.${traffic.protocol} or name) == name;
  in
    container.rules.networkTraffic.${direction}
    |> imap0 (ruleIndex: rule:
      ["ipv6" "ipv4"]
      |> concatMap (name: let
        family = families.${name};
        sources = filter (address: ipFamily address == name) (sourcesOf rule);
        destinations = filter (address: ipFamily address == name) rule.destinationAddresses;
        excluded = filter (address: ipFamily address == name) (rule.excludedDestinationAddresses or []);
      in
        optionals (sources != [] && destinations != []) (
          rule.allowedTraffic
          |> imap0 (trafficIndex: traffic:
            optional (fits name traffic) (
              match.${direction} family sources destinations
              + matchExcluded family "daddr" excluded
              + "${matchTraffic traffic} counter accept "
              + ''comment "${container.group}/${container.mid} ${direction}.${toString ruleIndex}.allowedTraffic.${toString trafficIndex}${family.suffix}"''
            ))
          |> concatLists
        )))
    |> concatLists;
in {
  # MODULES
  # -------
  # Built-in sigil modules, by their host parts: each registers its container
  # part through `services.sigil.containerModules`. Listed by hand, so their
  # order is visible and an unfinished module can be left out.
  imports = [
    ./_modules/credentials
    ./_modules/persistence
  ];

  options = let
    inherit (lib) hashString;
    inherit (lib.extra) ip;
    inherit (lib.extra.types) portRange;
    inherit (lib.extra.types.ip) addressWith networkWith;
    inherit (lib.extra.files.list) recursive;
    inherit (lib.attrsets) attrNames mapAttrs;
    inherit (lib.lists) any optional optionals singleton;
    inherit (lib.modules) mkBefore;
    inherit (lib.options) literalExpression mkEnableOption mkOption;
    inherit (lib.types) attrsOf deferredModule either enum listOf nonEmptyListOf nullOr port str submodule;
    inherit (lib.strings) concatStringsSep substring;
    inherit (lib.trivial) fromHexString;

    # IP TYPES
    # --------
    # Container addresses are single IPv6 hosts (/128) of the right scope.
    # Strings are still accepted and parsed; values are `lib.extra.ip` data.
    singleHostWithin = within:
      addressWith {
        version = 6;
        inherit within;
        singleHost = true;
      };

    # IPv6 or IPv4, by `ipFamily`. Each family's type checks only its own
    # family, as a check may throw on the other's text instead of failing.
    eitherFamily = types: let
      # A value that is no address or network fails the check, so the module
      # system names the option, instead of throwing in ipFamily.
      family = value: builtins.tryEval (ipFamily value);
      typeOf = value: types.${(family value).value};
    in
      lib.types.mkOptionType {
        name = "eitherFamily";
        description = "${types.ipv6.description} or ${types.ipv4.description}";
        check = value: (family value).success && (typeOf value).check value;
        merge = loc: defs: (typeOf (lib.lists.head defs).value).merge loc defs;
      };

    # HOST PARTS
    # ----------
    # Addresses set by the user are written as host parts: the low 64
    # bits only ("::10"), i.e. single hosts within ::/64. `apply` puts
    # them on their /64, so they read back as full addresses.
    hostParts = ip.network.fromCIDR 6 "::/64";

    # IPV4
    # ----
    # Containers' IPv4 addresses come from a /16 per host within the shared
    # address space (RFC 6598). They never leave the host: published ports
    # and masquerading translate them at its edge.
    sharedAddressSpace = ip.network.fromCIDR 4 "100.64.0.0/10";

    # Host parts on that /16: the low 16 bits only ("0.0.1.10").
    ipv4HostParts = ip.network.fromCIDR 4 "0.0.0.0/16";
  in {
    services.sigil = {
      enable = mkEnableOption "sigil";

      containerModules = mkOption {
        type = listOf deferredModule;
        default = [];
        internal = true;
        description = ''
          Container parts of sigil modules, imported into every container's
          options next to sigil's own. A module's host part registers its
          container part here and turns what containers set into host
          configuration.

          A container part declares options under its module's own name, and
          sets only container options: its own, plus `modules`, `nspawn.flags`
          and `nspawn.settings`. It gets the container's `config`, its `name`
          and `hostConfig`, the host's configuration.

          Define this unconditionally: never under `mkIf`, never from
          `settings.containers`. The containers' type is built from it, so a
          definition that depends on them recurses forever.
        '';
      };

      settings = {
        containers = mkOption {
          type = let
            # A single container, parameterized over the group it is declared in.
            # `mid` defaults to the attribute name and `group` to the enclosing
            # attribute, so neither has to be set at the call site.
            containerModule = let
              # ADDRESS DERIVATION
              # ------------------
              # The container's single host on a /64: its 64-bit interface
              # identifier is the first 16 hex digits of sha256(mid). Same
              # addresses as the former "<prefix>:<aaaa:bbbb:cccc:dddd>" strings.
              getHostAddress = subnet: mid:
                ip.address.singleHostRoute
                (ip.network.hostAddressFromHex subnet (hashString "sha256" mid));

              # The group's /64 within the ULA /48: the first 4 hex digits of
              # sha256(group) select one of its 2^16 subnets. Same subnets as the
              # former "<prefix>:<first 4 hex digits>" strings.
              getULASubnet = prefix: group:
                ip.network.subnetAt prefix 64
                (fromHexString (substring 0 4 (hashString "sha256" group)));

              # The container's IPv4 host part on its host's /16: the first 4
              # hex digits of sha256(mid), the same 16 bits that open its IPv6
              # interface identifier. Two octets, as "0.0.<high>.<low>".
              getIPv4HostPart = mid: let
                bits = fromHexString (substring 0 4 (hashString "sha256" mid));
                high = builtins.div bits 256;
              in "0.0.${toString high}.${toString (bits - high * 256)}";
            in
              group:
                submodule (
                  {
                    config,
                    name,
                    ...
                  } @ containerArgs: {
                    # Container parts of sigil modules.
                    imports = cfg.containerModules;

                    options = let
                      # EVALUATION
                      # ----------
                      # Address book handed to the container's own module system through
                      # `specialArgs.sigil`.
                      infosFor = container: {
                        inherit (container) mid group addresses;
                      };

                      # HOST PART RESOLUTION
                      # --------------------
                      # The container's group /64, home of its ULA and ULA extras.
                      ulaSubnet = getULASubnet cfg.settings.network.ula.prefix config.group;

                      onSubnet = subnet: hostPart:
                        ip.address.singleHostRoute (ip.network.hostAddress subnet hostPart);

                      # Throws without a GUA prefix; the assertion on
                      # addressesWithoutPrefix reports this first, for all containers.
                      onGUAPrefix = label: hostPart: let
                        prefix = cfg.settings.network.gua.prefix;
                      in
                        if prefix == null
                        then throw "sigil: ${config.group}/${config.mid} sets addresses.ipv6.${label}, but settings.network.gua.prefix is not set"
                        else onSubnet prefix hostPart;
                    in {
                      addresses = {
                        ipv6 = {
                          gua = mkOption {
                            type = nullOr (singleHostWithin hostParts);
                            default =
                              if cfg.settings.network.gua.prefix == null
                              then null
                              else getHostAddress hostParts config.mid;
                            defaultText = literalExpression ''
                              if config.services.sigil.settings.network.gua.prefix == null
                              then null
                              else "::<iid>"
                              # <iid>: first 16 hex digits of sha256(mid)
                            '';
                            example = "::10";
                            apply = hostPart:
                              if hostPart == null
                              then null
                              else onGUAPrefix "gua" hostPart;
                            description = ''
                              Globally routable address of the container.

                              Set as a host part on `settings.network.gua.prefix`,
                              e.g. `"::10"`. It reads back as the full address, as
                              `lib.extra.ip` address data (/128). Render with
                              `lib.extra.ip.toCompressed` or `toCIDR`.

                              Defaults to the container's derived interface
                              identifier when a GUA prefix is set, and to null
                              otherwise. Set it to null to opt out. Setting it
                              without a GUA prefix is an error, and so is the
                              host part `::` (the subnet-router anycast address).

                              Opting out while keeping `extra.gua` addresses leaves
                              the container reachable on them, but its outgoing
                              internet traffic then leaves from its ULA and fails:
                              extras are never chosen as source addresses.
                            '';
                          };

                          ula = mkOption {
                            type = singleHostWithin ip.ranges.ipv6.uniqueLocal;
                            readOnly = true;
                            default = getHostAddress ulaSubnet config.mid;
                            defaultText = literalExpression ''
                              <ula prefix>:<subnet>:<iid>/128
                              # <subnet>: first 4 hex digits of sha256(group)
                              # <iid>: first 16 hex digits of sha256(mid)
                            '';
                            description = ''
                              The container's identity on the internal network: a
                              unique local address derived from its group and MID, as
                              `lib.extra.ip` address data (/128, within fc00::/7).
                              Always present and read-only, so it stays unique across
                              hosts without coordination; a container's ULA changes
                              only with its group or MID.
                              Render with `lib.extra.ip.toCompressed` or `toCIDR`.
                            '';
                          };

                          extra = {
                            ula = mkOption {
                              type = attrsOf (singleHostWithin hostParts);
                              default = {};
                              example = {dns = "::53";};
                              apply = mapAttrs (_: onSubnet ulaSubnet);
                              description = ''
                                Additional unique local addresses, keyed by a name of
                                your choosing. Set as host parts on the container's
                                group /64 (that of its ULA), e.g. `dns = "::53"`; each
                                reads back as the full address, as `lib.extra.ip`
                                address data (/128).

                                They are added to `lo` as deprecated addresses: they
                                accept traffic but are never chosen as source
                                addresses, so a service that must send from one has
                                to bind to it. The host part `::` is an error, and so
                                is an address held twice, by this or another container.
                              '';
                            };

                            gua = mkOption {
                              type = attrsOf (singleHostWithin hostParts);
                              default = {};
                              apply = mapAttrs (name: onGUAPrefix "extra.gua.${name}");
                              description = ''
                                Additional globally routable addresses, keyed by a
                                name of your choosing. Set as host parts on
                                `settings.network.gua.prefix`, e.g. `ssh = "::22"`;
                                each reads back as the full address, as
                                `lib.extra.ip` address data (/128).

                                They are added to `lo` as deprecated addresses: they
                                accept traffic but are never chosen as source
                                addresses, so a service that must send from one has
                                to bind to it. Setting any without a GUA prefix is an
                                error, as are the host part `::` and an address held
                                twice, by this or another container.
                              '';
                            };
                          };
                        };

                        ipv4 = {
                          enable = mkEnableOption "an IPv4 address for this container, from the host's block (`settings.network.ipv4.prefix`)";

                          hostPart = mkOption {
                            type = nullOr (addressWith {
                              version = 4;
                              within = ipv4HostParts;
                              singleHost = true;
                            });
                            default = null;
                            example = "0.0.1.10";
                            description = ''
                              Replaces the derived host part of `address`: the low
                              16 bits on the host's block, e.g. `"0.0.1.10"`.

                              Only for resolving a collision, when two containers
                              derive the same address. Leave it null otherwise, so
                              the address stays derived. Setting it without `enable`
                              is an error, and so are the block's network and
                              broadcast host parts, `0.0.0.0` and `0.0.255.255`.
                            '';
                          };

                          address = mkOption {
                            type = nullOr (addressWith {
                              version = 4;
                              within = sharedAddressSpace;
                              singleHost = true;
                            });
                            readOnly = true;
                            default = let
                              inherit (config.addresses.ipv4) enable hostPart;
                              inherit (cfg.settings.network.ipv4) prefix;
                            in
                              # Without a block, an assertion lists every
                              # container that enables IPv4.
                              if !enable || prefix == null
                              then null
                              else
                                onSubnet prefix (
                                  if hostPart != null
                                  then hostPart
                                  else getIPv4HostPart config.mid
                                );
                            defaultText = literalExpression ''
                              if addresses.ipv4.enable
                              then "<ipv4 prefix>.<high>.<low>/32"
                              # <high>.<low>: first 4 hex digits of sha256(mid),
                              # or addresses.ipv4.hostPart when set
                              else null
                            '';
                            description = ''
                              The container's IPv4 address, as `lib.extra.ip`
                              address data (/32, within 100.64.0.0/10), or null
                              without `enable`. Read-only.

                              Its low 16 bits are the first 4 hex digits of
                              sha256(mid), the same bits that open the container's
                              IPv6 interface identifier, unless `hostPart` replaces
                              them. It changes only with the MID, the host's block
                              or `hostPart`.

                              It never leaves the host. Render with
                              `lib.extra.ip.toCompressed` or `toCIDR`.
                            '';
                          };
                        };
                      };

                      addressesWithoutPrefix = mkOption {
                        type = listOf str;
                        internal = true;
                        visible = false;
                        readOnly = true;
                        # Read from the raw definitions, so nothing is resolved
                        # (resolving a host part without its prefix throws).
                        default = optionals (cfg.settings.network.gua.prefix == null) (
                          optional (any (hostPart: hostPart != null) containerArgs.options.addresses.ipv6.gua.definitions) "gua"
                          # Names only: their values are not resolved.
                          ++ map (name: "extra.gua.${name}") (attrNames config.addresses.ipv6.extra.gua)
                        );
                        description = ''
                          Labels (relative to `addresses.ipv6`) of host parts this
                          container sets although their prefix is not configured.
                          Collected by an assertion that lists every such container.
                        '';
                      };

                      rules = {
                        networkTraffic = let
                          # TRAFFIC RULES
                          # -------------
                          # Incoming and outgoing rules share their kinds of traffic
                          # and address types. Every list in a rule is written out;
                          # only outgoing sources have a default.
                          allowedTraffic = mkOption {
                            type = nonEmptyListOf (submodule {
                              options = {
                                protocol = mkOption {
                                  type = enum ["tcp" "udp" "sctp" "icmpv6" "icmp"];
                                  description = ''
                                    Protocol of the allowed traffic. `icmpv6` applies to
                                    the rule's IPv6 sources and destinations only, `icmp`
                                    to its IPv4 ones.
                                  '';
                                };
                                ports = mkOption {
                                  type = listOf (either port portRange);
                                  default = [];
                                  example = literalExpression ''
                                    [ 80 443 { from = 8000; to = 8080; } ]
                                  '';
                                  description = ''
                                    Destination ports, as numbers or `{ from; to; }` ranges.
                                    Required for `tcp`, `udp` and `sctp`, and an error for
                                    `icmpv6` and `icmp`, which have no ports.
                                  '';
                                };
                              };
                            });
                            example = literalExpression ''
                              [ { protocol = "tcp"; ports = [ 22 ]; } { protocol = "icmpv6"; } ]
                            '';
                            description = "What traffic is allowed, by protocol and destination port.";
                          };

                          # The container's side of a rule: single hosts of either
                          # family.
                          singleHosts = nonEmptyListOf (eitherFamily {
                            ipv6 = singleHostWithin null;
                            ipv4 = addressWith {
                              version = 4;
                              within = null;
                              singleHost = true;
                            };
                          });

                          # The other side: single hosts or networks of either
                          # family, read back as networks. Address first: a bare
                          # address is not valid CIDR, so trying the network type
                          # first would throw instead of falling through.
                          hostOrNetwork = eitherFamily {
                            ipv6 = either (singleHostWithin null) (networkWith {version = 6;});
                            ipv4 = either (addressWith {
                              version = 4;
                              within = null;
                              singleHost = true;
                            }) (networkWith {version = 4;});
                          };

                          hostsOrNetworks = nonEmptyListOf hostOrNetwork;

                          asNetworks = map (address:
                            if ip.isAddress address
                            then ip.address.getNetwork address
                            else address);

                          # One incoming rule: traffic from any source, to any
                          # destination, of any allowed kind.
                          incomingRule = submodule {
                            options = {
                              sourceAddresses = mkOption {
                                type = hostsOrNetworks;
                                apply = asNetworks;
                                example = ["::/0" "fd00:1:2:3::10" "0.0.0.0/0"];
                                description = ''
                                  Where the traffic may come from: IPv6 or IPv4 single-host
                                  addresses or networks, as `lib.extra.ip` data or text.
                                  They read back as networks, a single host as its /128 or
                                  /32. Name remote containers through their hosts'
                                  `services.sigil.settings.containers`.

                                  Sources apply to the destinations of their own family:
                                  IPv6 sources to IPv6 destinations, IPv4 to IPv4. Each
                                  family named here needs a destination of that family.
                                '';
                              };

                              destinationAddresses = mkOption {
                                type = singleHosts;
                                example = literalExpression ''
                                  with config.services.sigil.settings.containers.<group>.<uuid>.addresses;
                                    [ ipv6.extra.gua.ssh ipv4.address ]
                                '';
                                description = ''
                                  Which of the container's own addresses the traffic may reach,
                                  IPv6 or IPv4. An address the container does not hold is an
                                  error, and so is a family here without a source of that
                                  family.
                                '';
                              };

                              inherit allowedTraffic;
                            };
                          };

                          # One outgoing rule: the mirror of an incoming rule, from
                          # the container's own addresses to anywhere.
                          outgoingRule = submodule {
                            options = {
                              destinationAddresses = mkOption {
                                type = hostsOrNetworks;
                                apply = asNetworks;
                                example = ["::/0" "0.0.0.0/0" "fd00:1:2::/48"];
                                description = ''
                                  Where the traffic may go: IPv6 or IPv4 single-host
                                  addresses or networks, as `lib.extra.ip` data or text.
                                  They read back as networks, a single host as its /128 or
                                  /32.

                                  Destinations apply to the sources of their own family.
                                  IPv4 destinations need `addresses.ipv4.enable`.
                                '';
                              };

                              excludedDestinationAddresses = mkOption {
                                type = listOf hostOrNetwork;
                                default = [];
                                apply = asNetworks;
                                example = literalExpression ''
                                  with lib.extra.ip.ranges.ipv4; private ++ sharedAddressSpace ++ linkLocal
                                '';
                                description = ''
                                  Where the traffic may not go, even though a destination
                                  covers it: IPv6 or IPv4 single-host addresses or networks,
                                  read back as networks. Mostly to narrow "anywhere"
                                  (`0.0.0.0/0`) to the internet, leaving out private and
                                  special-purpose ranges, which no rule can name on its own.

                                  Exclusions apply to the destinations of their own family.
                                  Each family named here needs a destination of that family.
                                  Exclusions narrow this rule only: another rule naming an
                                  excluded network still allows it.
                                '';
                              };

                              inherit allowedTraffic;

                              sourceAddresses = mkOption {
                                type = nullOr singleHosts;
                                default = null;
                                example = literalExpression ''
                                  with config.services.sigil.settings.containers.<group>.<uuid>.addresses;
                                    [ ipv6.gua ipv4.address ]
                                '';
                                description = ''
                                  Which of the container's own addresses the traffic may
                                  come from, IPv6 or IPv4. `null` means all of them. An
                                  address the container does not hold is an error, and so
                                  is a family here without a destination of that family.
                                '';
                              };
                            };
                          };
                        in {
                          incoming = mkOption {
                            type = listOf incomingRule;
                            default = [];
                            example = literalExpression ''
                              [
                                {
                                  sourceAddresses = [ "::/0" ];
                                  destinationAddresses = [ config.services.sigil.settings.containers.<group>.<uuid>.addresses.ipv6.extra.gua.ssh ];
                                  allowedTraffic = [ { protocol = "tcp"; ports = [ 22 ]; } ];
                                }
                              ]
                            '';
                            description = ''
                              Traffic this container accepts, as rules of sources,
                              destinations and allowed traffic. A packet is accepted
                              when one rule matches its source, its destination and
                              its protocol and port.

                              They are enforced in two places. The container's own
                              firewall accepts what they allow, next to any openings
                              set by hand, so it also covers traffic from the host
                              itself. The host checks traffic it forwards to the
                              container against them.
                            '';
                          };

                          outgoing = mkOption {
                            type = listOf outgoingRule;
                            default = [];
                            example = literalExpression ''
                              [
                                {
                                  destinationAddresses = [ "::/0" "0.0.0.0/0" ];
                                  allowedTraffic = [ { protocol = "tcp"; ports = [ 443 ]; } ];
                                }
                              ]
                            '';
                            description = ''
                              Traffic this container starts, as rules of destinations,
                              allowed traffic and, optionally, sources. A connection is
                              allowed when one rule matches its source, its destination
                              and its protocol and port. Replies to allowed connections,
                              and to connections the container accepted, always pass.

                              They cover everything the host forwards away from the
                              container, to other hosts over the overlay as much as to
                              the internet. Traffic to containers on the same host is
                              decided by their incoming rules, and traffic to the host
                              by its firewall.

                              Undeclared traffic is rejected and counted in the host's
                              `undeclared-outgoing` counter.
                            '';
                          };
                        };

                        publishedPorts = mkOption {
                          type = listOf (submodule ({config, ...}: {
                            options = {
                              protocol = mkOption {
                                type = enum ["tcp" "udp" "sctp"];
                                description = "Protocol of the published port.";
                              };
                              port = mkOption {
                                type = port;
                                description = "The port inside the container.";
                              };
                              hostPort = mkOption {
                                type = port;
                                default = config.port;
                                defaultText = literalExpression "port";
                                description = "The port on the host's public IPv4 address.";
                              };
                            };
                          }));
                          default = [];
                          example = literalExpression ''
                            [
                              { protocol = "tcp"; port = 443; }
                              { protocol = "udp"; port = 443; }
                              { protocol = "tcp"; port = 22; hostPort = 2222; }
                            ]
                          '';
                          description = ''
                            Ports of this container reachable on the host's public IPv4
                            address (`settings.network.ipv4.publicAddress`), forwarded by
                            destination NAT. Connections keep the client's address.

                            Publishing makes a port reachable, the incoming rules
                            (`rules.networkTraffic.incoming`) decide who may use it:
                            each published port needs an incoming rule
                            with an IPv4 source that allows it to the container's IPv4
                            address. The container needs IPv4 (`addresses.ipv4.enable`),
                            and a host port can be published only once per protocol.

                            The host itself cannot reach published ports through its
                            public address. Published traffic is forwarded, not delivered
                            to the host, so the host's firewall does not open it, and a
                            host service listening on the same port is no longer
                            reachable over that address.
                          '';
                        };
                      };

                      group = mkOption {
                        type = str;
                        default = group;
                        defaultText = literalExpression "group";
                        description = ''
                          Group this container belongs to. Determines the ULA /64
                          prefix its address is derived from.
                        '';
                      };

                      mid = mkOption {
                        type = str;
                        default = name;
                        defaultText = literalExpression "name";
                        description = ''
                          Container identity. Must be a valid UUID: it is passed
                          verbatim to `systemd-nspawn --uuid=` and seeds the
                          container's interface identifier.
                        '';
                      };

                      nspawn = {
                        settings = mkOption {
                          inherit ((options.systemd.nspawn.type.getSubOptions []).settings) type;
                          default = {};
                          description = "Nspawn configuration (same as `systemd.nspawn.settings`).";
                        };
                        flags = mkOption {
                          type = listOf str;
                          default = [];
                          example = ["--drop-capability=CAP_SYS_CHROOT"];
                          description = ''
                            Flags passed to the systemd-nspawn command.
                            See {manpage}`systemd-nspawn(1)` for details.
                          '';
                        };
                      };

                      modules = mkOption {
                        type = listOf deferredModule;
                        default = [];
                        description = ''
                          NixOS modules of this container, evaluated together with
                          the shared module set.
                        '';
                      };

                      evaluation = mkOption {
                        type = lib.types.unspecified;
                        readOnly = true;
                        default = import "${toString pkgs.path}/nixos/lib/eval-config.nix" {
                          prefix = ["sigil" "containers" config.group config.mid];
                          system = null;

                          modules =
                            config.modules
                            ++ recursive ./_container
                            ++ (recursive (self + "/nix/modules/nixos"))
                            ++ [
                              (_: {
                                imports = singleton (modulesPath + "/misc/nixpkgs/read-only.nix");

                                config = {
                                  nixpkgs = {
                                    inherit pkgs;
                                  };
                                };
                              })

                              # CONTAINER FIREWALL
                              # ------------------
                              (_: {
                                # The container's incoming rules, added to the NixOS
                                # firewall's input-allow chain next to any openings set
                                # by hand. They only accept, so nothing set by hand
                                # stops working.
                                networking.firewall.extraInputRules = concatStringsSep "\n" (ruleLines "incoming" config);
                              })
                            ];

                          specialArgs = {
                            hostConfig = host.config;

                            hostName = config.mid;

                            sigil = {
                              self = infosFor config;
                              containers =
                                mapAttrs (_: mapAttrs (_: infosFor)) cfg.settings.containers;
                              inherit linkLocal;
                            };

                            inherit lib self;
                          };
                        };
                      };
                    };

                    config = {
                      # Container parts read host-wide settings through it.
                      _module.args.hostConfig = host.config;

                      nspawn = {
                        # No flags are a requirement for sigil to work correctly, but
                        # having a stable machine id can improve debugging experience.
                        flags = mkBefore [
                          "--settings=trusted"
                          "--keep-unit"
                          "--quiet"
                          # If you decide to use systemd credentials for services inside the container
                          # then having a stable machine id is a must, as host-key based encryption
                          # ties generated credential.secret to a machine id (tpm2 would require a
                          # bind mount and a device passthrough). If your machine id changes, then
                          # your credential.secret WILL BE DELETED when a decryption by any service
                          # is attempted WITHOUT A WARNING.
                          "--uuid=${config.mid}"
                          "--machine=${config.mid}"
                        ];
                      };
                    };
                  }
                );
          in
            attrsOf (
              submodule ({name, ...}: {
                freeformType = attrsOf (containerModule name);
              })
            );

          # Container values coerce to their MID.
          apply = mapAttrs (
            _group:
              mapAttrs (
                _: container:
                  container
                  // {
                    __toString = self: self.mid;
                  }
              )
          );

          default = {};
          description = ''
            Declarative systemd-nspawn containers, keyed by group and
            then by container UUID.
          '';
        };

        network = {
          hostAddress = mkOption {
            type = singleHostWithin ip.ranges.ipv6.uniqueLocal;
            example = "fd00:1:2::1";
            description = ''
              The host's own address on the internal network: a single
              host within fc00::/7, as `lib.extra.ip` address data (/128).
              The host-side routes toward containers' unique local
              addresses prefer it as source address (`PreferredSource=`).

              It may lie outside `ula.prefix`. Inside it, it must stay out
              of every group /64, as those belong to the containers.
              sigil does not assign it to an interface.

              Replaces `ula.source`, which still works as a deprecated
              alias.
            '';
          };

          gua = {
            prefix = mkOption {
              type = nullOr (networkWith {
                version = 6;
                within = ip.ranges.ipv6.globalUnicast;
                prefixLength = 64;
              });
              default = null;
              example = "2001:db8:1:2::/64";
              description = ''
                A /64 GUA prefix managed by the host, within 2000::/3. Given as
                CIDR or as its four groups (`"2001:db8:1:2"`). Containers' GUAs
                are host parts on it. When null, containers get no globally
                routable address and are reachable only via ULA.
              '';
            };
          };
          ula = {
            prefix = mkOption {
              type = networkWith {
                version = 6;
                within = ip.ranges.ipv6.uniqueLocal;
                prefixLength = 48;
              };
              example = "fd00:1:2::/48";
              description = ''
                A /48 ULA prefix managed by the host, within fc00::/7. Given as
                CIDR or as its three groups (`"fd00:1:2"`). Each group of
                containers gets one /64 of it.
              '';
            };
          };

          ipv4 = {
            prefix = mkOption {
              type = nullOr (networkWith {
                version = 4;
                within = sharedAddressSpace;
                prefixLength = 16;
              });
              default = null;
              example = "100.65.0.0/16";
              description = ''
                A /16 of IPv4 addresses for this host's containers, within
                100.64.0.0/10 (shared address space, RFC 6598), as CIDR.
                Containers that set `addresses.ipv4.enable` get one address
                each from it. When null, no container can have IPv4.

                The addresses never leave the host, so blocks may repeat
                across hosts. Separate blocks keep logs unambiguous and
                leave room for routing between hosts later.

                Avoid it on a host whose own uplink lies in 100.64.0.0/10,
                as behind carrier-grade NAT: routes to its containers would
                cover parts of that network.
              '';
            };

            publicAddress = mkOption {
              type = nullOr (addressWith {
                version = 4;
                within = null;
                singleHost = true;
              });
              default = null;
              example = "192.0.2.10";
              description = ''
                The host's public IPv4 address, where containers' published
                ports are reachable (`rules.publishedPorts`), as text or `lib.extra.ip`
                address data (/32). An address the host holds on its uplink.
                When null, nothing can be published.
              '';
            };
          };
        };
      };
    };
  };

  config = let
    inherit (lib.extra) ip;
    inherit (lib.extra.sigil) containerList;
    inherit (lib.attrsets) attrValues filterAttrs mapAttrsToList mergeAttrsList;
    inherit (lib.lists) all any concatLists concatMap elem filter groupBy imap0 length optional singleton unique;
    inherit (lib.modules) mkIf mkMerge;
    inherit (lib.strings) concatStringsSep optionalString;
  in let
    # Flat container list, evaluating each container
    # exactly once and carrying the result along.
    containers = rec {
      all = containerList config;

      lib = {
        # f :: container -> attrset; results merged into one attrset
        mapToAttrs = f: mergeAttrsList (map f all);

        # f :: container -> list; results concatenated into one list
        mapToList = f: concatMap f all;
      };
    };

    # Addresses of the containers with IPv4. Everything IPv4 is generated
    # only while there are any, so hosts without them stay as they are.
    ipv4Addresses =
      containers.all
      |> filter (container: container.addresses.ipv4.address != null)
      |> map (container: ip.toCompressed container.addresses.ipv4.address);

    hasIPv4 = ipv4Addresses != [];

    # Every published port, with its container and its place in
    # `rules.publishedPorts`.
    published = containers.lib.mapToList (container:
      container.rules.publishedPorts
      |> imap0 (index: entry:
        entry
        // {
          inherit container;
          label = "${container.group}/${container.mid} rules.publishedPorts.${toString index}";
        }));

    describePublished = entry: "${entry.label} (${entry.protocol} ${toString entry.hostPort} to ${toString entry.port})";
  in
    mkIf cfg.enable (mkMerge [
      (
        mkIf (cfg.settings.containers != {}) (
          mkMerge [
            {
              assertions = let
                # Every address a container holds, labelled with the option it
                # comes from (relative to addresses.ipv6).
                addressEntries = container: let
                  inherit (container.addresses.ipv6) ula gua extra;
                  unresolvable = container.addressesWithoutPrefix;
                  named = kind:
                    mapAttrsToList (name: address: {
                      label = "extra.${kind}.${name}";
                      inherit address;
                    });
                in
                  (
                    [
                      {
                        label = "ula";
                        address = ula;
                      }
                    ]
                    # Skip a GUA that cannot be resolved.
                    ++ optional (!(elem "gua" unresolvable) && gua != null) {
                      label = "gua";
                      address = gua;
                    }
                    ++ named "ula" extra.ula
                    ++ named "gua" extra.gua
                  )
                  # Labels are checked without touching the addresses, so
                  # unresolvable extras are never forced.
                  |> filter (entry: !(elem entry.label unresolvable))
                  |> map (entry: entry // {container = "${container.group}/${container.mid}";});

                entries = containers.lib.mapToList addressEntries;

                # The same address held twice would get conflicting /128 host
                # routes. All addresses are /128 data, so grouping by canonical
                # text is the same as comparing the data.
                clashes =
                  entries
                  |> groupBy (entry: ip.toCompressed entry.address)
                  |> filterAttrs (_: holders: length holders > 1);

                describeClash = address: entries: "  ${address}: ${concatStringsSep ", " (entries |> map (entry: "${entry.container} (${entry.label})"))}";

                describeContainer = container: label: "${container.group}/${container.mid} (${label})";

                # Host parts set although their prefix is missing.
                withoutPrefix =
                  containers.lib.mapToList (container:
                    map (describeContainer container) container.addressesWithoutPrefix);

                # The /64 an address lies in.
                subnetOf = address: ip.address.getNetwork (ip.address.withPrefixLength 64 address);

                # The all-zero host part is the subnet-router anycast address:
                # an address equal to the network address of its /64.
                isSubnetRouterAnycast = address:
                  ip.toCompressed address == ip.toCompressed (subnetOf address);

                # Groups whose /64 holds the host address. Every group /64
                # lies in the ULA /48, so an address outside it never clashes.
                groupsHoldingHostAddress =
                  containers.all
                  |> filter (container: ip.network.contains (subnetOf container.addresses.ipv6.ula) cfg.settings.network.hostAddress)
                  |> map (container: container.group)
                  |> unique;

                subnetRouterAnycast =
                  entries
                  |> filter (entry: isSubnetRouterAnycast entry.address)
                  |> map (entry: "${entry.container} (${entry.label})");

                # A container's rules in one direction, each labelled with its
                # position.
                rulesOf = direction: container:
                  container.rules.networkTraffic.${direction}
                  |> imap0 (index: rule: rule // {label = "${container.group}/${container.mid} rules.networkTraffic.${direction}.${toString index}";});

                allRules = container: rulesOf "incoming" container ++ rulesOf "outgoing" container;

                # The addresses a container holds: those from addressEntries,
                # which skips unresolvable ones, and its IPv4 address.
                ownAddresses = container:
                  (addressEntries container |> map (entry: ip.toCompressed entry.address))
                  ++ optional (container.addresses.ipv4.address != null) (ip.toCompressed container.addresses.ipv4.address);

                # Addresses on the container's side of its rules that it does
                # not hold: incoming destinations, outgoing sources.
                notHeld = direction: side:
                  containers.lib.mapToList (container: let
                    own = ownAddresses container;
                  in
                    rulesOf direction container
                    |> concatMap (rule:
                      (
                        if rule.${side} == null
                        then []
                        else rule.${side}
                      )
                      |> filter (address: !(elem (ip.toCompressed address) own))
                      |> map (address: "  ${rule.label}: ${ip.toCompressed address}")));

                foreignDestinations = notHeld "incoming" "destinationAddresses";
                foreignSources = notHeld "outgoing" "sourceAddresses";

                # Missing ports where the protocol has them, ports where it has
                # none, and ranges that run backwards.
                portErrors = containers.lib.mapToList (container:
                  allRules container
                  |> concatMap (rule:
                    rule.allowedTraffic
                    |> imap0 (index: traffic: let
                      where = "  ${rule.label}.allowedTraffic.${toString index} (${traffic.protocol})";
                      hasPorts = !(icmpFamilies ? ${traffic.protocol});
                      backwards = traffic.ports |> filter (port: builtins.isAttrs port && port.from > port.to);
                    in
                      optional (hasPorts && traffic.ports == []) "${where}: needs ports"
                      ++ optional (!hasPorts && traffic.ports != []) "${where}: takes no ports"
                      ++ map (range: "${where}: range ${toString range.from}-${toString range.to} runs backwards") backwards)
                    |> concatLists));

                families = ["ipv6" "ipv4"];

                familyName = {
                  ipv6 = "IPv6";
                  ipv4 = "IPv4";
                };

                familiesOf = addresses: families |> filter (family: any (address: ipFamily address == family) addresses);

                # Sources and destinations are paired by family. A source or
                # destination without a partner of its family, or ICMP without
                # its family's pair, would silently match nothing, and an
                # exclusion without a destination of its family would exclude
                # nothing. Outgoing rules without sources take the families of
                # the container's own addresses: IPv6 always, IPv4 once
                # enabled.
                familyErrors = containers.lib.mapToList (container: let
                  ownFamilies = ["ipv6"] ++ optional (container.addresses.ipv4.address != null) "ipv4";
                in
                  allRules container
                  |> concatMap (rule: let
                    implicitSources = rule.sourceAddresses == null;
                    sources =
                      if implicitSources
                      then ownFamilies
                      else familiesOf rule.sourceAddresses;
                    destinations = familiesOf rule.destinationAddresses;
                    excluded = familiesOf (rule.excludedDestinationAddresses or []);
                    pairs = filter (family: elem family destinations) sources;
                  in
                    (families
                      |> concatMap (family: let
                        name = familyName.${family};
                      in
                        optional (!implicitSources && elem family sources && !(elem family destinations)) "  ${rule.label}: ${name} sources but no ${name} destination"
                        ++ optional (elem family destinations && !(elem family sources)) (
                          if implicitSources
                          then "  ${rule.label}: ${name} destinations need addresses.${family}.enable"
                          else "  ${rule.label}: ${name} destinations but no ${name} source"
                        )
                        ++ optional (elem family excluded && !(elem family destinations)) "  ${rule.label}: ${name} exclusions but no ${name} destination"))
                    ++ (rule.allowedTraffic
                      |> imap0 (index: traffic:
                        optional (icmpFamilies ? ${traffic.protocol} && !(elem icmpFamilies.${traffic.protocol} pairs))
                        "  ${rule.label}.allowedTraffic.${toString index} (${traffic.protocol}): needs an ${familyName.${icmpFamilies.${traffic.protocol}}} source and destination")
                      |> concatLists)));

                # IPV4
                # ----
                describeIPv4 = container: "${container.group}/${container.mid}";

                # Containers that enable IPv4 although the host has no block.
                ipv4WithoutPrefix =
                  if cfg.settings.network.ipv4.prefix != null
                  then []
                  else
                    containers.all
                    |> filter (container: container.addresses.ipv4.enable)
                    |> map describeIPv4;

                # A replacement host part with no address to replace.
                ipv4HostPartWithoutEnable =
                  containers.all
                  |> filter (container: !container.addresses.ipv4.enable && container.addresses.ipv4.hostPart != null)
                  |> map describeIPv4;

                ipv4Entries =
                  containers.all
                  |> filter (container: container.addresses.ipv4.address != null)
                  |> map (container: {
                    container = describeIPv4 container;
                    address = ip.toCompressed container.addresses.ipv4.address;
                  });

                # Derived addresses can collide: 16 bits from the MID.
                ipv4Clashes =
                  ipv4Entries
                  |> groupBy (entry: entry.address)
                  |> filterAttrs (_: holders: length holders > 1);

                describeIPv4Clash = address: holders: "  ${address}: ${concatStringsSep ", " (map (entry: entry.container) holders)}";

                # The block's network and broadcast addresses. Only read when
                # a container has an address, so the block is set.
                ipv4Reserved = let
                  reserved =
                    ["0.0.0.0" "0.0.255.255"]
                    |> map (hostPart: ip.toCompressed (ip.network.hostAddress cfg.settings.network.ipv4.prefix hostPart));
                in
                  ipv4Entries
                  |> filter (entry: elem entry.address reserved)
                  |> map (entry: "${entry.container} (${entry.address})");

                # PUBLISHED PORTS
                # ---------------
                publishedWithoutIPv4 =
                  published
                  |> filter (entry: entry.container.addresses.ipv4.address == null)
                  |> map (entry: describeIPv4 entry.container)
                  |> unique;

                # Whether an incoming rule lets IPv4 traffic of the entry's
                # protocol and port reach the container's IPv4 address.
                allowedByRule = entry: let
                  address = ip.toCompressed entry.container.addresses.ipv4.address;
                  coversPort = port:
                    if builtins.isAttrs port
                    then port.from <= entry.port && entry.port <= port.to
                    else port == entry.port;
                in
                  entry.container.rules.networkTraffic.incoming
                  |> any (rule:
                    any (source: ipFamily source == "ipv4") rule.sourceAddresses
                    && any (destination: ip.toCompressed destination == address) rule.destinationAddresses
                    && any (traffic: traffic.protocol == entry.protocol && any coversPort traffic.ports) rule.allowedTraffic);

                publishedWithoutRule =
                  published
                  |> filter (entry: entry.container.addresses.ipv4.address != null && !(allowedByRule entry))
                  |> map (entry: "  ${describePublished entry}");

                publishedTwice =
                  published
                  |> groupBy (entry: "${entry.protocol} ${toString entry.hostPort}")
                  |> filterAttrs (_: entries: length entries > 1);

                describePublishedTwice = port: entries: "  ${port}: ${concatStringsSep ", " (map (entry: entry.label) entries)}";
              in [
                {
                  assertion = let
                    mids = map (container: container.mid) containers.all;
                  in
                    builtins.length (unique mids) == builtins.length mids;
                  message = "sigil: Machine ID (MID) used by more than one container";
                }
                {
                  assertion = all (c: builtins.match "[0-9a-f-]{36}" c.mid != null) containers.all;
                  message = "sigil: Machine ID (MID) must be a UUID (passed to --uuid=)";
                }
                {
                  assertion = withoutPrefix == [];
                  message = "sigil: settings.network.gua.prefix is not set, but GUA host parts are: ${concatStringsSep ", " withoutPrefix}";
                }
                {
                  assertion = subnetRouterAnycast == [];
                  message = "sigil: host part :: is the subnet-router anycast address and cannot be a container address: ${concatStringsSep ", " subnetRouterAnycast}";
                }
                {
                  assertion = groupsHoldingHostAddress == [];
                  message = "sigil: settings.network.hostAddress ${ip.toCompressed cfg.settings.network.hostAddress} lies in the /64 of group ${concatStringsSep ", " groupsHoldingHostAddress}, which belongs to its containers";
                }
                {
                  assertion = clashes == {};
                  message = concatStringsSep "\n" (["sigil: addresses held more than once:"] ++ mapAttrsToList describeClash clashes);
                }
                {
                  assertion = foreignDestinations == [];
                  message = concatStringsSep "\n" (["sigil: traffic rules name destinations their container does not hold:"] ++ foreignDestinations);
                }
                {
                  assertion = foreignSources == [];
                  message = concatStringsSep "\n" (["sigil: outgoing traffic rules name sources their container does not hold:"] ++ foreignSources);
                }
                {
                  assertion = portErrors == [];
                  message = concatStringsSep "\n" (["sigil: traffic rules with invalid ports:"] ++ portErrors);
                }
                {
                  assertion = familyErrors == [];
                  message = concatStringsSep "\n" (["sigil: traffic rules with parts that would match nothing:"] ++ familyErrors);
                }
                {
                  assertion = config.networking.nftables.enable;
                  message = "sigil: source validation runs on nftables, but networking.nftables.enable is not set";
                }
                {
                  assertion = ipv4WithoutPrefix == [];
                  message = "sigil: settings.network.ipv4.prefix is not set, but containers enable IPv4: ${concatStringsSep ", " ipv4WithoutPrefix}";
                }
                {
                  assertion = ipv4HostPartWithoutEnable == [];
                  message = "sigil: addresses.ipv4.hostPart is set without addresses.ipv4.enable: ${concatStringsSep ", " ipv4HostPartWithoutEnable}";
                }
                {
                  assertion = ipv4Clashes == {};
                  message = concatStringsSep "\n" (["sigil: IPv4 addresses held more than once (set addresses.ipv4.hostPart on all but one):"] ++ mapAttrsToList describeIPv4Clash ipv4Clashes);
                }
                {
                  assertion = published == [] || cfg.settings.network.ipv4.publicAddress != null;
                  message = "sigil: containers publish ports, but settings.network.ipv4.publicAddress is not set";
                }
                {
                  assertion = publishedWithoutIPv4 == [];
                  message = "sigil: containers publish ports without addresses.ipv4.enable: ${concatStringsSep ", " publishedWithoutIPv4}";
                }
                {
                  assertion = publishedWithoutRule == [];
                  message = concatStringsSep "\n" (["sigil: published ports no incoming rule allows from an IPv4 source to the container's IPv4 address:"] ++ publishedWithoutRule);
                }
                {
                  assertion = publishedTwice == {};
                  message = concatStringsSep "\n" (["sigil: host ports published more than once:"] ++ mapAttrsToList describePublishedTwice publishedTwice);
                }
                {
                  assertion = ipv4Reserved == [];
                  message = "sigil: the network and broadcast addresses of settings.network.ipv4.prefix cannot be container addresses (set addresses.ipv4.hostPart): ${concatStringsSep ", " ipv4Reserved}";
                }
              ];
            }
            {
              systemd = {
                network = {
                  config = {
                    networkConfig = mkMerge [
                      {
                        IPv6Forwarding = true;
                      }
                      # Only switched on, never off. While a container has
                      # IPv4, HOST FILTERING drops all other forwarded IPv4.
                      (mkIf hasIPv4 {
                        IPv4Forwarding = true;
                      })
                    ];
                  };
                };
              };
            }
            {
              # SYSTEMD SERVICE
              # ---------------
              systemd = let
                systemd-nspawn.service.name = mid: "systemd-nspawn@${mid}";
              in {
                services = containers.lib.mapToAttrs (container: {
                  ${systemd-nspawn.service.name container.mid} = {
                    overrideStrategy = "asDropin";
                    restartTriggers = [
                      # Changes to Container Configuration
                      (builtins.toJSON container.evaluation.config.system.build.toplevel)
                      # Changes to Container's Nspawn Unit
                      (builtins.toJSON globalConfig.systemd.nspawn.${container.mid})
                    ];
                    serviceConfig = {
                      ExecStart = [
                        ""
                        (builtins.concatStringsSep " " ((singleton "systemd-nspawn") ++ container.nspawn.flags))
                      ];
                    };
                  };
                });

                targets = {
                  machines = {
                    wants = containers.lib.mapToList (container: [
                      "${systemd-nspawn.service.name container.mid}.service"
                    ]);
                  };
                };

                tmpfiles = {
                  settings = containers.lib.mapToAttrs (container: {
                    "10-systemd-nspawn-${container.mid}" = {
                      "/var/lib/machines/${container.mid}/usr".d = {
                        user = "524288";
                        group = "524288";
                      };
                    };
                  });
                };
              };
            }
            {
              # NSPAWN CONFIG
              # -------------
              systemd = {
                nspawn = containers.lib.mapToAttrs (container: {
                  ${container.mid} = {
                    settings = mkMerge [
                      container.nspawn.settings
                      {
                        Exec = {
                          PrivateUsers = "pick";
                          LinkJournal = "try-host";
                          Parameters = "${container.evaluation.config.system.build.toplevel}/init";
                          Ephemeral = true;
                          Timezone = "off";
                          Boot = false;
                          KillSignal = "SIGRTMIN+3";
                        };
                        Files = {
                          PrivateUsersOwnership = "chown";
                          BindReadOnly = [
                            "/nix/store:/nix/store:idmap"
                          ];
                        };
                        Network = {
                          Private = true;
                          VirtualEthernet = true;
                        };
                      }
                    ];
                  };
                });
              };
            }
            {
              # NETWORK CONFIG
              # --------------
              systemd = let
                systemd-nspawn.ve.altname = mid: "ve-${mid}";
              in {
                network = {
                  networks = containers.lib.mapToAttrs (container: {
                    "10-${systemd-nspawn.ve.altname container.mid}" = {
                      networkConfig = {
                        IPv6LinkLocalAddressGenerationMode = "none";
                      };
                      matchConfig = {
                        Name = systemd-nspawn.ve.altname container.mid;
                        Kind = "veth";
                      };
                      addresses =
                        [
                          {
                            Address = linkLocal.ipv6.host |> ip.toCIDR;
                          }
                        ]
                        ++ optional (container.addresses.ipv4.address != null) {
                          Address = linkLocal.ipv4.host |> ip.toCIDR;
                        };
                      # Container addresses are /128 and /32 by type, so toCIDR
                      # yields host routes.
                      routes = let
                        inherit (container.addresses.ipv6) ula gua extra;
                        ipv4 = container.addresses.ipv4.address;

                        guaRoute = address: {
                          Destination = address |> ip.toCIDR;
                          Gateway = linkLocal.ipv6.container |> ip.toCompressed;
                          GatewayOnLink = true;
                        };

                        ulaRoute = address:
                          guaRoute address
                          // {
                            PreferredSource = cfg.settings.network.hostAddress |> ip.toCompressed;
                          };

                        # The host reaches the container from its link-local
                        # end, the one address it holds on every such veth.
                        ipv4Route = address: {
                          Destination = address |> ip.toCIDR;
                          Gateway = linkLocal.ipv4.container |> ip.toCompressed;
                          GatewayOnLink = true;
                          PreferredSource = linkLocal.ipv4.host |> ip.toCompressed;
                        };
                      in
                        optional (gua != null) (guaRoute gua)
                        ++ [(ulaRoute ula)]
                        ++ map guaRoute (attrValues extra.gua)
                        ++ map ulaRoute (attrValues extra.ula)
                        ++ optional (ipv4 != null) (ipv4Route ipv4);
                    };
                  });
                };
              };
            }
            {
              # SOURCE VALIDATION
              # -----------------
              # Container addresses are accepted only from their own veth. Always
              # on: it drops only forged traffic, so both counters stay at zero.
              # Runs at priority raw, before conntrack and the routing decision,
              # so forged packets never reach the host's or containers' rules.
              #
              # A route lookup on the source address must lead back out the
              # interface the packet came in on (strict reverse path), which
              # needs no interface names: nspawn shortens `ve-<mid>` with a hash.
              networking.nftables.tables.sigil = {
                family = "inet";
                content = let
                  # Each address on its own (/128): the /48 may be shared with
                  # other hosts, whose containers arrive over the overlay.
                  addresses =
                    containers.lib.mapToList (container: let
                      inherit (container.addresses.ipv6) ula gua extra;
                    in
                      [ula]
                      ++ optional (gua != null) gua
                      ++ attrValues extra.ula
                      ++ attrValues extra.gua)
                    |> map ip.toCompressed;
                in ''
                  counter forged-on-veth {
                    comment "from a container's veth, with a source address that is not the container's"
                  }

                  counter forged-container-address {
                    comment "with a container's source address, from anywhere but its veth"
                  }

                  set container-addresses {
                    type ipv6_addr
                    elements = { ${concatStringsSep ", " addresses} }
                  }

                  chain validate-source {
                    type filter hook prerouting priority raw; policy accept;

                    # Duplicate address detection and MLD, sent before the
                    # container's link-local address is in use.
                    iifname "ve-*" ip6 saddr :: icmpv6 type { nd-neighbor-solicit, mld-listener-report, mld2-listener-report } accept

                    # From a container: its own addresses or IPv6 link-local
                    # only. A container without IPv4 has no route back over
                    # its veth, so all of its IPv4 is dropped here too.
                    iifname "ve-*" fib saddr . iif oif missing counter name forged-on-veth drop

                    # To a container's address: only through its own veth.
                    ip6 saddr @container-addresses fib saddr . iif oif missing counter name forged-container-address drop
                  }
                '';
              };
            }
            (mkIf hasIPv4 {
              # IPV4
              # ----
              # Only while a container has IPv4, so hosts without any keep
              # their ruleset. Shares the `inet sigil` table and its counters.
              #
              # Source validation as for IPv6. The container's link-local end
              # (169.254.0.2) is never a valid source: the host has no route
              # to it, since it repeats on every veth.
              #
              # Forwarding: the host forwards IPv4 to containers, where
              # HOST FILTERING applies their incoming rules, from them,
              # where OUTGOING FILTERING applies their outgoing rules, and
              # replies. Nothing else.
              #
              # Masquerading: container addresses never leave the host. IPv4
              # from a container to anywhere but another container here takes
              # the address of the interface it leaves by. NAT sees only a
              # connection's first packet, and only once the forward chains
              # have accepted it, so only declared connections are translated.
              # Their replies are translated back by connection tracking.
              networking.nftables.tables.sigil.content = ''
                counter foreign-ipv4 {
                  comment "forwarded IPv4 that is neither to nor from a container, nor a reply"
                }

                set container-ipv4-addresses {
                  type ipv4_addr
                  elements = { ${concatStringsSep ", " ipv4Addresses} }
                }

                chain validate-source-ipv4 {
                  type filter hook prerouting priority raw; policy accept;

                  ip saddr @container-ipv4-addresses fib saddr . iif oif missing counter name forged-container-address drop
                }

                chain filter-ipv4 {
                  type filter hook forward priority filter; policy accept;

                  meta nfproto != ipv4 accept
                  ct state established,related accept
                  ip daddr @container-ipv4-addresses accept
                  ip saddr @container-ipv4-addresses accept
                  counter name foreign-ipv4 drop
                }

                chain masquerade-ipv4 {
                  type nat hook postrouting priority srcnat; policy accept;

                  ip saddr @container-ipv4-addresses ip daddr != @container-ipv4-addresses counter masquerade
                }
              '';
            })
            (mkIf (published != []) {
              # PUBLISHED PORTS
              # ---------------
              # Destination NAT from the host's public IPv4 address to the
              # container, before the routing decision. The connection then
              # passes HOST FILTERING like any traffic to the container, and
              # its replies are translated back by connection tracking.
              networking.nftables.tables.sigil.content = let
                public = ip.toCompressed cfg.settings.network.ipv4.publicAddress;

                line = entry:
                  "ip daddr ${public} ${entry.protocol} dport ${toString entry.hostPort} "
                  + "counter dnat ip to ${ip.toCompressed entry.container.addresses.ipv4.address}:${toString entry.port} "
                  + ''comment "${entry.label}"'';
              in ''
                chain publish {
                  type nat hook prerouting priority dstnat; policy accept;

                  ${concatStringsSep "\n  " (map line published)}
                }
              '';
            })
            {
              # HOST FILTERING
              # --------------
              # Forwarded traffic to container addresses must be allowed by a
              # traffic rule of the container holding the destination. Shares
              # the `inet sigil` table with source validation.
              networking.nftables.tables.sigil.content = let
                drop = "drop";

                # Appended to the IPv6 line, so hosts without IPv4 containers
                # keep the same ruleset, blank lines included.
                ipv4NotForAContainer = optionalString hasIPv4 "\n  ip daddr != @container-ipv4-addresses accept";
              in ''
                counter undeclared-incoming {
                  comment "forwarded to a container, allowed by no traffic rule"
                }

                counter invalid-incoming {
                  comment "forwarded to a container, belonging to no known connection"
                }

                chain filter-incoming {
                  type filter hook forward priority filter; policy accept;

                  # Not for a container: left to the host's other rules.
                  ip6 daddr != @container-addresses accept${ipv4NotForAContainer}

                  # Replies to allowed connections, and their ICMPv6 errors.
                  ct state established,related accept
                  ct state invalid counter name invalid-incoming ${drop}

                  # ICMPv6 errors that IPv6 needs to work (path MTU among them).
                  icmpv6 type { destination-unreachable, packet-too-big, time-exceeded, parameter-problem } accept

                  ${concatStringsSep "\n  " (containers.lib.mapToList (ruleLines "incoming"))}

                  counter name undeclared-incoming ${drop}
                }
              '';
            }
            {
              # OUTGOING FILTERING
              # ------------------
              # Forwarded traffic from container addresses must be allowed by
              # an outgoing rule of the container holding the source. Not to
              # containers on this host, which HOST FILTERING decides by
              # their incoming rules. Traffic to the host itself is never
              # forwarded, so its firewall decides. Source validation has
              # made sure a container's address comes from that container.
              #
              # Undeclared traffic is rejected, so programs fail at once
              # instead of waiting for a timeout.
              networking.nftables.tables.sigil.content = let
                reject = [
                  "meta l4proto tcp counter name undeclared-outgoing reject with tcp reset"
                  "counter name undeclared-outgoing reject with icmpx admin-prohibited"
                ];

                # Without IPv4 containers, no IPv4 is from a container: source
                # validation drops what they send.
                ipv4NotFromAContainer =
                  if hasIPv4
                  then "\n  ip saddr != @container-ipv4-addresses accept"
                  else "\n  meta nfproto ipv4 accept";
                ipv4ToAContainer = optionalString hasIPv4 "\n  ip daddr @container-ipv4-addresses accept";
              in ''
                counter undeclared-outgoing {
                  comment "forwarded from a container, allowed by no outgoing rule"
                }

                chain filter-outgoing {
                  type filter hook forward priority filter; policy accept;

                  # Not from a container: left to the host's other rules.
                  ip6 saddr != @container-addresses accept${ipv4NotFromAContainer}

                  # Replies, to the container's own connections and to those
                  # it accepted, and their ICMPv6 errors.
                  ct state established,related accept

                  # ICMPv6 errors that IPv6 needs to work (path MTU among them).
                  icmpv6 type { destination-unreachable, packet-too-big, time-exceeded, parameter-problem } accept

                  # To a container on this host: left to HOST FILTERING.
                  ip6 daddr @container-addresses accept${ipv4ToAContainer}

                  ${concatStringsSep "\n  " (containers.lib.mapToList (ruleLines "outgoing"))}

                  ${concatStringsSep "\n  " reject}
                }
              '';
            }
          ]
        )
      )
    ]);
}
