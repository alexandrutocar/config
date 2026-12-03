# PERSISTENCE
# -----------
# Host part of the persistence module: the host's stores, the directories
# containers persist on them, and checks on what containers declare.
{
  config,
  lib,
  ...
}: let
  inherit (lib.attrsets) attrNames listToAttrs nameValuePair;
  inherit (lib.extra.sigil) containerList;
  inherit (lib.lists) all concatMap elem filter length tail unique;
  inherit (lib.modules) mkIf mkMerge;
  inherit (lib.options) literalExpression mkOption;
  inherit (lib.strings) concatStringsSep hasInfix hasPrefix splitString;
  inherit (lib.types) attrsOf nullOr pathWith str submodule;

  cfg = config.services.sigil;

  persistence = import ./lib.nix {inherit lib;};

  entriesOf = persistence.entries cfg.settings.storage;

  # Absolute and normalized: no trailing slash, no empty, "." or ".."
  # segments. Nor a colon, which separates the parts of nspawn's `Bind=`.
  isNormalized = path:
    hasPrefix "/" path
    && path != "/"
    && !(hasInfix ":" path)
    && all (segment: !(elem segment ["" "." ".."])) (tail (splitString "/" path));

  # Containers with at least one entry on a declared store.
  using =
    containerList config
    |> map (container: {
      inherit container;
      entries = entriesOf container |> filter (entry: entry.hostPath != null);
    })
    |> filter (using: using.entries != []);
in {
  # The backup submodule, which adds `copy` to every entry.
  imports = [./backup];

  options.services.sigil.settings.storage = mkOption {
    type = attrsOf (submodule {
      options = {
        root = mkOption {
          type = pathWith {
            absolute = true;
            inStore = false;
          };
          example = "/state";
          description = ''
            Where the store is mounted on the host. A container's `<path>`
            on it lives at `<root>/var/lib/machines/<mid><path>`.
          '';
        };

        zfsDataset = mkOption {
          type = nullOr str;
          default = null;
          example = "pool/state";
          description = ''
            The ZFS dataset mounted at `root`, which persistence's backup
            submodule snapshots. Null for a store that is not on ZFS.
          '';
        };
      };
    });
    default = {};
    example = literalExpression ''
      {
        state = { root = "/state"; zfsDataset = "pool/state"; };
        blobs = { root = "/blobs"; zfsDataset = "pool/blobs"; };
      }
    '';
    description = ''
      The host's stores, which containers persist paths on with
      `persistence.stores.<store>`. Sigil does not mount them.
    '';
  };

  config = mkMerge [
    # Registration: never under mkIf.
    {
      services.sigil.containerModules = [./container.nix];
    }

    (mkIf cfg.enable {
      assertions =
        containerList config
        |> concatMap (container: let
          label = "sigil: ${container.group}/${container.mid}";
          stores = attrNames cfg.settings.storage;
          entries = entriesOf container;
        in
          # Each store named is declared.
          (attrNames container.persistence.stores
            |> map (store: {
              assertion = elem store stores;
              message = "${label} persistence.stores.${store}: no such store. The host declares: ${concatStringsSep ", " stores}.";
            }))
          # Each path is absolute and normalized.
          ++ (entries
            |> map (entry: {
              assertion = isNormalized entry.path;
              message = ''${label} persistence.stores.${entry.store}."${entry.path}": not an absolute, normalized path, without a trailing slash, empty, "." or ".." segments or a colon.'';
            }))
          # No path is declared twice, on one store or on two.
          ++ (entries
            |> map (entry: entry.path)
            |> unique
            |> map (path: let
              on = entries |> filter (entry: entry.path == path) |> map (entry: entry.store);
            in {
              assertion = length on == 1;
              message = ''${label} persistence.stores: "${path}" is declared ${toString (length on)} times, on ${concatStringsSep ", " on}.'';
            })));

      # Directories are created when missing. Mode and owner are left alone,
      # so services inside keep chowning their own.
      systemd.tmpfiles.settings =
        using
        |> map ({
          container,
          entries,
        }:
          nameValuePair "10-sigil-persistence-${container.mid}" (
            entries
            |> filter (entry: entry.type == "directory")
            |> map (entry: nameValuePair entry.hostPath {d = {};})
            |> listToAttrs
          ))
        |> filter (settings: settings.value != {})
        |> listToAttrs;

      # A container starts only once its stores are mounted.
      systemd.services =
        using
        |> map ({
          container,
          entries,
        }:
          nameValuePair "systemd-nspawn@${container.mid}" {
            unitConfig.RequiresMountsFor = map (entry: entry.hostPath) entries;
          })
        |> listToAttrs;
    })
  ];
}
