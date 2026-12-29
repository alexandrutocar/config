{
  options,
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.inngest;

  settingsFormat = pkgs.formats.json {};
in {
  options = let
    inherit (lib.attrsets) filterAttrs;
    inherit (lib.options) literalMD mkEnableOption mkOption mkPackageOption;
    inherit (lib.types) attrsOf listOf nullOr port path str submodule;
  in {
    services.inngest = {
      # Common
      # ------
      enable = mkEnableOption "the self-hosted Inngest server";

      package = mkPackageOption pkgs "inngest" {};

      # Group/User
      # ----------
      group = mkOption {
        type = str;
        default = "inngest";
        description = "Group the server runs as. Only created by the module if left at the default.";
      };

      user = mkOption {
        type = str;
        default = "inngest";
        description = "User the server runs as. Only created by the module if left at the default.";
      };

      # Configuration
      # -------------
      settings = mkOption {
        default = {};
        example = {
          sdk-url = ["http://127.0.0.1:3000/api/inngest"];
          queue-workers = 50;
        };
        description = ''
          Inngest configuration. Keys are the long flag names listed by
          `inngest start --help`, without the leading dashes.

          These end up in the world-readable Nix store, so do not put secrets here.
        '';
        type = submodule {
          freeformType = settingsFormat.type;

          options = {
            host = mkOption {
              type = str;
              default = "127.0.0.1";
              example = "0.0.0.0";
              description = ''
                Address the event API, platform API and dashboard listen on.

                This does not apply to the Connect gateway and its gRPC ports,
                which always listen on all interfaces. The server also sends traces
                to itself through `localhost`, so use a loopback or wildcard address.
              '';
            };

            port = mkOption {
              type = port;
              default = 8288;
              description = "Port of the event API, platform API and dashboard.";
            };

            connect-gateway-port = mkOption {
              type = port;
              default = 8289;
              description = "Port of the gateway used by Connect workers.";
            };

            connect-gateway-grpc-port = mkOption {
              type = port;
              default = 50052;
              description = "Internal gRPC port of the Connect gateway.";
            };

            connect-executor-grpc-port = mkOption {
              type = port;
              default = 50053;
              description = "Internal gRPC port of the Connect executor.";
            };

            sdk-url = mkOption {
              type = listOf str;
              default = [];
              example = ["http://127.0.0.1:3000/api/inngest"];
              description = "`serve()` URLs of the applications to sync.";
            };

            sqlite-dir = mkOption {
              type = path;
              default = "/var/lib/inngest";
              description = ''
                Directory of the SQLite database. A directory outside
                {file}`/var/lib/inngest` must already exist and be writable by the
                `inngest` user.
              '';
            };

            redis-uri = mkOption {
              type = nullOr str;
              default = null;
              example = "redis://redis.example.com:6379/0";
              description = ''
                Redis URI for the queue and run state. An embedded in-memory store
                is used when unset.
              '';
            };
          };
        };
      };

      environment = mkOption {
        type = attrsOf str;
        default = {};
        example = {
          LOG_LEVEL = "debug";
          INNGEST_EXPERIMENTAL_PROM_METRICS = "1";
        };
        description = ''
          Extra environment variables for the server. These end up in the
          world-readable Nix store, so do not put secrets here.
        '';
      };

      # Auxiliary Services
      # ------------------
      redis = {
        createLocally =
          mkEnableOption "a local Redis server for the Inngest queue and run state"
          // {
            default = true;
            example = false;
          };
      };

      # Generated (Read-Only) Values
      # ----------------------------
      configFile = mkOption {
        type = path;
        readOnly = true;
        # Unset (null) options are dropped so that Inngest's own defaults apply.
        default = settingsFormat.generate "inngest.json" (
          filterAttrs (_: value: value != null) cfg.settings
        );
        defaultText = literalMD "generated from {option}`services.inngest.settings`";
        description = "Path of the generated configuration file.";
      };
    };
  };

  config = let
    inherit (lib.lists) any optional;
    inherit (lib.meta) getExe;
    inherit (lib.modules) mkDefault mkIf mkMerge;
    inherit (lib.strings) optionalString;
  in
    mkIf cfg.enable (mkMerge [
      # Common
      # ------
      {
        systemd.services.inngest = {
          description = "Inngest server";

          documentation = ["https://www.inngest.com/docs/self-hosting"];

          wantedBy = ["multi-user.target"];
          wants = ["network-online.target"];
          after = ["network-online.target"];

          serviceConfig = mkMerge [
            {
              StateDirectory = "inngest";
              StateDirectoryMode = "0750";
              WorkingDirectory = "/var/lib/inngest";
              Restart = "on-failure";
              RestartSec = 5;
              # In-progress steps are finished before the server exits.
              TimeoutStopSec = "5min";
            }
            (let
              bindsPrivilegedPort = any (port: port < 1024) [
                cfg.settings.port
                cfg.settings.connect-gateway-port
                cfg.settings.connect-gateway-grpc-port
                cfg.settings.connect-executor-grpc-port
              ];
            in {
              ReadWritePaths =
                optional (cfg.settings.sqlite-dir != "/var/lib/inngest") cfg.settings.sqlite-dir;
              AmbientCapabilities = optional bindsPrivilegedPort "CAP_NET_BIND_SERVICE";
              CapabilityBoundingSet = optionalString bindsPrivilegedPort "CAP_NET_BIND_SERVICE";
              LockPersonality = true;
              NoNewPrivileges = true;
              PrivateDevices = true;
              PrivateTmp = true;
              ProtectClock = true;
              ProtectControlGroups = true;
              ProtectHome = true;
              ProtectHostname = true;
              ProtectKernelLogs = true;
              ProtectKernelModules = true;
              ProtectKernelTunables = true;
              ProtectProc = "invisible";
              ProtectSystem = "strict";
              RestrictAddressFamilies = [
                "AF_INET"
                "AF_INET6"
                "AF_NETLINK"
                "AF_UNIX"
              ];
              RestrictNamespaces = true;
              RestrictRealtime = true;
              RestrictSUIDSGID = true;
              SystemCallArchitectures = "native";
              SystemCallFilter = [
                "@system-service"
                "~@privileged"
              ];
              UMask = "0077";
            })
          ];
        };
      }
      # Group/User
      # ----------
      {
        systemd.services.inngest.serviceConfig = {
          Group = cfg.group;
          User = cfg.user;
        };

        users.groups = mkIf (cfg.group == options.services.inngest.group.default) {
          ${cfg.group} = {};
        };
        users.users = mkIf (cfg.user == options.services.inngest.user.default) {
          ${cfg.user} = {
            inherit (cfg) group;
            isSystemUser = true;
          };
        };
      }
      # Configuration
      # -------------
      {
        systemd.services.inngest = {
          environment =
            {
              HOME = "/var/lib/inngest";
              # Disables telemetry and the update check.
              DO_NOT_TRACK = mkDefault "1";
            }
            // cfg.environment;

          serviceConfig = {
            ExecStart = mkDefault "${getExe cfg.package} start --config ${cfg.configFile}";
          };
        };
      }
      # Auxiliary Services
      # ------------------
      (mkIf cfg.redis.createLocally (let
        cfg = config.services.redis.servers.inngest;
      in {
        services.inngest.settings.redis-uri = "unix://${cfg.unixSocket}";

        services.redis.servers.inngest = {
          enable = true;
          # Unix socket only. Pending runs live here, so log every write.
          port = 0;
          appendOnly = true;
        };

        systemd.services.inngest = {
          after = ["redis-inngest.service"];
          requires = ["redis-inngest.service"];

          serviceConfig = {
            SupplementaryGroups = [cfg.group];
          };
        };
      }))
    ]);
}
