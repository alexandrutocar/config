# PERSISTENCE
# -----------
# Container part of the persistence module: each entry of
# `persistence.<store>` persists one path of the container on one of the
# host's stores, bound in from `<store root>/var/lib/machines/<mid><path>`.
{
  config,
  hostConfig,
  lib,
  ...
}: let
  inherit (lib.lists) filter;
  inherit (lib.modules) mkIf;
  inherit (lib.options) literalExpression mkOption;
  inherit (lib.types) attrsOf bool enum listOf str submodule;

  persistence = import ./lib.nix {inherit lib;};

  # Parents first. Entries on an undeclared store are left out; the host
  # part reports them.
  entries =
    persistence.entries hostConfig.services.sigil.settings.storage config
    |> filter (entry: entry.hostPath != null);

  bindsWith = readOnly:
    entries
    |> filter (entry: entry.readOnly == readOnly)
    |> map (entry: "${entry.hostPath}:${entry.path}:idmap");

  binds = bindsWith false;
  readOnlyBinds = bindsWith true;
in {
  options = {
    persistence = mkOption {
      type = attrsOf (listOf (submodule {
        options = {
          path = mkOption {
            type = str;
            example = "/var/lib/pocket-id";
            description = ''
              The path inside the container. Absolute and normalized: no
              trailing slash, no empty, `.` or `..` segments, and no colon.
            '';
          };

          type = mkOption {
            type = enum ["directory" "file"];
            example = "file";
            description = ''
              What the path is. The host creates a missing directory, owned by
              root, and leaves its mode and owner alone after that. It does not
              create files: nspawn refuses to start while a file's source is
              missing, so a file (an SSH host key, say) has to be put on the
              host first.
            '';
          };

          readOnly = mkOption {
            type = bool;
            default = false;
            description = "Whether the container gets the path read-only.";
          };
        };
      }));
      default = {};
      example = literalExpression ''
        {
          state = [
            {
              path = "/var/lib/navidrome";
              type = "directory";
            }
            {
              path = "/etc/ssh/ssh_host_ed25519_key";
              type = "file";
            }
          ];

          blobs = [
            {
              path = "/var/lib/navidrome/libraries";
              type = "directory";
            }
          ];
        }
      '';
      description = ''
        Paths of the container persisted on the host's stores
        (`services.sigil.settings.storage`): per store, a list of entries,
        each with its path inside the container and its type. Everything
        else is lost when the ephemeral container stops.

        `<path>` on a store mounted at `<root>` lives on the host at
        `<root>/var/lib/machines/<mid><path>`. A path may sit inside another,
        on the same store or on another: the parent is mounted first.
      '';
    };
  };

  config = {
    nspawn.settings.Files = {
      Bind = mkIf (binds != []) binds;
      BindReadOnly = mkIf (readOnlyBinds != []) readOnlyBinds;
    };
  };
}
