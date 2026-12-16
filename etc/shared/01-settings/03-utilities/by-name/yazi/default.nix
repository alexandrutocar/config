{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) genAttrs;
  inherit (lib.modules) mkMerge;
in {
  programs = {
    yazi = {
      initLua = ./_yazi_init/init.lua;

      enable = true;

      flavors = {
        inherit (pkgs.yaziFlavors) red;
      };

      settings = {
        yazi = mkMerge [
          {
            mgr = {
              # ────────────────────────────────────────────────────────────────────────
              # NOTE: Symlink target is displayed in status bar instead of entry line.
              # ────────────────────────────────────────────────────────────────────────
              show_symlink = false;
            };
          }
          {
            plugin = let
              # Network mounts: no preloading or previewing here (each preview would
              # download the file). Yazi matches the path you are browsing, not where a
              # symlink points, so add the paths of any symlinks into the mount as well,
              # e.g. "/home/you/share".
              remoteMounts = ["/mnt/share"];

              noop = map (mount: {
                url = "${mount}/**";
                run = "noop";
              });
            in {
              prepend_preloaders = noop remoteMounts;
              prepend_previewers = noop remoteMounts;
            };
          }
        ];
        theme = {
          flavor = genAttrs ["dark" "light"] (_: "red");
        };
      };
    };
  };
}
