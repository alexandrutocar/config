# Copyright (c) 2003-2025 Eelco Dolstra and the Nixpkgs/NixOS contributors
#
# Permission is hereby granted, free of charge, to any person obtaining
# a copy of this software and associated documentation files (the
# "Software"), to deal in the Software without restriction, including
# without limitation the rights to use, copy, modify, merge, publish,
# distribute, sublicense, and/or sell copies of the Software, and to
# permit persons to whom the Software is furnished to do so, subject to
# the following conditions:
#
# The above copyright notice and this permission notice shall be
# included in all copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
# EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
# MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
# NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
# LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
# OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
# WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
#
# ────────────────────────────────────────────────────────────────────────
# NOTE: This module keeps the general structure of the upstream one but
#       applies a few adjustments tailored to my setup. Only the pieces
#       I actually use are kept; unused options have been trimmed. Some
#       defaults have been changed/removed to reduce noise and clutter.
# ────────────────────────────────────────────────────────────────────────
{
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) mapAttrsToList;
  inherit (lib.debug) traceSeq;
  inherit (lib.lists) filter optional toList;
  inherit (lib.strings) concatLines concatMapStringsSep escapeShellArgs hasPrefix literalExpression removeSuffix;
  inherit (lib.trivial) boolToYesNo;
  inherit (lib) isAttrs isBool isList isInt isString;

  cfg = config.services.nsd;

  # A string without whitespace is quoted (so "" and paths stay valid).
  # A string *with* whitespace is written verbatim, because nsd.conf splits
  # values into tokens: `provide-xfr: 192.0.2.1 NOKEY` is two tokens, and
  # quoting the whole value makes it one, which nsd-checkconf rejects.
  # For a single value that contains spaces, write the quotes yourself:
  #   identity = ''"my name server"'';
  toValue = v:
    if builtins.match ".*[[:space:]].*" v != null
    then v
    else ''"${v}"'';

  toOption = indent: n: v: "${indent}${toString n}: ${v}";

  toConf = indent: n: v:
    if builtins.isFloat v
    then (toOption indent n (builtins.toJSON v))
    else if isInt v
    then (toOption indent n (toString v))
    else if isBool v
    then (toOption indent n (boolToYesNo v))
    else if isString v
    then (toOption indent n (toValue v))
    else if isList v
    then (concatMapStringsSep "\n" (toConf indent n) v)
    else if isAttrs v
    then (concatLines (["${indent}${n}:"] ++ (mapAttrsToList (toConf "${indent}  ") v)))
    else throw (traceSeq v "services.nsd.settings: unexpected type");

  normalizeZone = removeSuffix ".";
  zoneEntries = filter isAttrs (toList (cfg.settings.zone or []));

  # Explicit order, so keys, tls-auth and patterns always come before the
  # zones that reference them (nsd requires patterns to be defined first).
  sectionOrder = ["key" "tls-auth" "pattern" "zone" "remote-control" "verify" "dnstap"];
  otherSections = builtins.attrNames (removeAttrs cfg.settings (["server"] ++ sectionOrder));
  renderSection = n: optional (cfg.settings ? ${n}) (toConf "" n cfg.settings.${n});

  confNoServer = concatLines (lib.concatMap renderSection (sectionOrder ++ otherSections));
  confServer = concatLines (
    mapAttrsToList (toConf "  ") cfg.settings.server
  );

  confFileUnchecked = pkgs.writeText "nsd.conf" ''
    server:
    ${confServer}
    ${confNoServer}
  '';

  storeZones = filter (z: z ? name && z ? zonefile && isString z.zonefile && hasPrefix builtins.storeDir z.zonefile) zoneEntries;

  confFile = pkgs.runCommandLocal "nsd-checkconf" {} ''
    cp ${confFileUnchecked} nsd.conf
    ${finalPackage}/bin/nsd-checkconf nsd.conf

    # Zone files that live in the store are checked at build time.
    ${concatMapStringsSep "\n" (z: "${finalPackage}/bin/nsd-checkzone ${escapeShellArgs [(normalizeZone z.name) z.zonefile]}") storeZones}

    cp ${confFileUnchecked} $out
  '';

  finalPackage = cfg.package.override {
    ratelimit = true;
    zoneStats = true;
  };

  chrootValue = cfg.settings.server.chroot or "";
in {
  # Disabled the upstream module,
  # This is a simplified rewrite.
  disabledModules = [
    "services/networking/nsd.nix"
  ];

  options = let
    inherit (lib.types) attrsOf bool float int listOf oneOf path str submodule;
    inherit (lib.options) mkEnableOption mkOption mkPackageOption;
  in {
    services.nsd = {
      enable = mkEnableOption "Name Server Daemon";

      package = mkPackageOption pkgs "nsd" {};

      user = mkOption {
        type = str;
        default = "nsd";
        description = "User account under which NSD runs.";
      };

      group = mkOption {
        type = str;
        default = "nsd";
        description = "Group under which NSD runs.";
      };

      stateDir = mkOption {
        type = path;
        default = "/var/lib/nsd";
        description = "Directory holding all state for NSD to run.";
      };

      settings = mkOption {
        default = {};
        type = submodule {
          freeformType = let
            validSettingsPrimitiveTypes = oneOf [
              int
              str
              bool
              float
            ];
            validSettingsTypes = oneOf [
              validSettingsPrimitiveTypes
              (listOf validSettingsPrimitiveTypes)
            ];
            settingsType = oneOf [
              str
              (attrsOf validSettingsTypes)
            ];
          in
            attrsOf (oneOf [
              settingsType
              (listOf settingsType)
            ])
            // {
              description = ''
                nsd.conf configuration type. The format consist of an attribute
                set of settings. Each settings can be either one value, a list of
                values or an attribute set. The allowed values are integers,
                strings, booleans or floats.
              '';
            };

          options = {
            remote-control.control-enable = mkOption {
              type = bool;
              default = false;
              internal = true;
            };
          };
        };
        example = literalExpression ''
          {
            server = {
              interface = [ "127.0.0.1" ];
            };
            zone = [{
              name = "ueuie.dev";
              zonefile = "/var/lib/nsd/zones/%s.zone";
              # whitespace-separated values are written unquoted:
              provide-xfr = [ "192.0.2.2 NOKEY" ];
            }];
            remote-control.control-enable = true;
          };
        '';
        description = ''
          Declarative NSD configuration
          See the {manpage}`nsd.conf(5)` manpage for a list of
          available options. Strings containing whitespace are written
          verbatim (multi-token values such as ACLs), all others quoted.
        '';
      };
    };
  };

  config = let
    inherit (lib.modules) mkDefault mkIf;
  in
    mkIf cfg.enable {
      services.nsd.settings = {
        server = {
          # The systemd sandbox below replaces NSD's own chroot.
          chroot = mkDefault "";
          username = mkDefault cfg.user;

          # Directory for 'zonefile:' files.
          zonesdir = mkDefault "${cfg.stateDir}";

          # systemd tracks the process; no pidfile needed (as upstream's unit).
          pidfile = mkDefault "";
          xfrdfile = mkDefault "${cfg.stateDir}/var/xfrd.state";
          xfrdir = mkDefault "${cfg.stateDir}/tmp";
          zonelistfile = mkDefault "${cfg.stateDir}/var/zone.list";
          # The compiled-in default points into the read-only Nix store.
          cookie-secret-file = mkDefault "${cfg.stateDir}/var/cookiesecrets.txt";

          # stderr and syslog both end up in the journal; log once.
          log-only-syslog = mkDefault true;
        };

        remote-control = {
          control-enable = mkDefault false;
          # A unix socket needs no TLS keys (nsd-control-setup) at all.
          control-interface = mkDefault "/run/nsd/nsd.ctl";
        };
      };

      environment = {
        systemPackages = [finalPackage];
        etc."nsd/nsd.conf".source = "${confFile}";
      };

      users.groups.${cfg.group}.gid = config.ids.gids.nsd;

      users.users.${cfg.user} = {
        description = "NSD service user";
        home = cfg.stateDir;
        createHome = true;
        uid = config.ids.uids.nsd;
        inherit (cfg) group;
      };

      systemd.services.nsd = {
        description = "NSD authoritative only domain name service";

        after = ["network-online.target"];
        wants = ["network-online.target"];
        wantedBy = ["multi-user.target"];

        startLimitBurst = 4;
        startLimitIntervalSec = 5 * 60; # 5 mins
        serviceConfig = {
          # Built with --enable-systemd; readiness comes from the xfrd child.
          Type = "notify";
          NotifyAccess = "all";
          ExecStart = "${finalPackage}/sbin/nsd -d -c ${confFile}";
          # SIGHUP re-reads changed zone files.
          ExecReload = "${pkgs.coreutils}/bin/kill -HUP $MAINPID";
          KillMode = "mixed";
          Restart = "always";
          RestartSec = "4s";

          RuntimeDirectory = "nsd";
          RuntimeDirectoryMode = "0750";

          # NSD starts as root to bind port 53, then drops to `username`.
          CapabilityBoundingSet =
            [
              "CAP_NET_BIND_SERVICE"
              "CAP_SETUID"
              "CAP_SETGID"
              "CAP_CHOWN"
              "CAP_DAC_OVERRIDE"
              "CAP_FOWNER"
            ]
            ++ optional (chrootValue != "") "CAP_SYS_CHROOT";
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ReadWritePaths = [cfg.stateDir];
          ProtectHome = true;
          PrivateTmp = true;
          PrivateDevices = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectKernelLogs = true;
          ProtectControlGroups = true;
          ProtectClock = true;
          ProtectHostname = true;
          RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX" "AF_NETLINK"];
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          LockPersonality = true;
          MemoryDenyWriteExecute = true;
          SystemCallArchitectures = "native";
          # chroot(2) is not part of @system-service (see NSD's contrib unit).
          SystemCallFilter = ["@system-service"] ++ optional (chrootValue != "") "chroot";
        };

        preStart = ''
          rm -Rf "${cfg.stateDir}/private/"
          rm -Rf "${cfg.stateDir}/tmp/"

          install -dm 0700 -o "${cfg.user}" -g "${cfg.group}" "${cfg.stateDir}/private"
          install -dm 0700 -o "${cfg.user}" -g "${cfg.group}" "${cfg.stateDir}/tmp"
          install -dm 0700 -o "${cfg.user}" -g "${cfg.group}" "${cfg.stateDir}/var"
        '';
      };
    };
}
