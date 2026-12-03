# PERSISTENCE
# -----------
# What both parts of the persistence module, and its backup submodule,
# need from a container's entries: each one flattened, with the
# store it is on and its path on the host.
{lib}: let
  inherit (lib.attrsets) mapAttrsToList;
  inherit (lib.lists) concatLists sort;
in rec {
  # Where `path` of the container `mid` lives on a store mounted at `root`.
  hostPath = root: mid: path: "${root}/var/lib/machines/${mid}${path}";

  # A container's entries, sorted by path, so parents come before children.
  # `hostPath` is null on a store the host does not declare, which the host
  # part reports; nothing else uses such an entry.
  entries = stores: container:
    container.persistence.stores
    |> mapAttrsToList (store:
      map (entry:
        entry
        // {
          inherit store;
          hostPath =
            if stores ? ${store}
            then hostPath stores.${store}.root container.mid entry.path
            else null;
        }))
    |> concatLists
    |> sort (a: b: a.path < b.path);
}
