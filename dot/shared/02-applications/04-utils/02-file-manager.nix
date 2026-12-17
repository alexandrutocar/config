{
  osConfig,
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  inherit (lib.attrsets) genAttrs recursiveUpdate;
  inherit (lib.meta) getExe getExe';
in let
  host = osConfig.programs.yazi;
in {
  programs = {
    yazi = {
      inherit (host) flavors initLua plugins;

      enable = true;

      theme = host.settings.theme or {};

      keymap = recursiveUpdate (host.settings.keymap or {}) {
        mgr = {
          prepend_keymap = let
            hostKeys = host.settings.keymap.mgr.prepend_keymap or [];
            userKeys = [
              {
                on = "<A-o>";
                run = "open --interactive";
                desc = "Yazi's own opener menu (reveal, extract, …)";
              }
              {
                on = "O";
                run = "shell --orphan -- open-with %s";
                desc = "Open with…";
              }
              {
                on = "!";
                run = "shell --orphan -- ${config.home.sessionVariables.TERMINAL}";
                desc = "New terminal here";
              }
              {
                on = "y";
                run = [
                  ''shell -- for path in %s; do echo "file://$path"; done | ${getExe' pkgs.wl-clipboard "wl-copy"} -t text/uri-list''
                  "yank"
                ];
                desc = "Yank, and copy the files to the clipboard";
              }
              {
                on = "<C-n>";
                run = "shell -- ${getExe pkgs.dragon-drop} -x -i -T -a %s";
                desc = "Drag the selected files into another app";
              }
            ];
          in
            userKeys ++ hostKeys;
        };
      };

      settings = {
        opener = {
          open = [
            {
              run = "open-with --default %s";
              orphan = true;
              desc = "Open";
              for = "linux";
            }
          ];
          play = [
            {
              run = "open-with --default %s";
              orphan = true;
              desc = "Play";
              for = "linux";
            }
          ];
        };

        plugin = let
          networkMounts = ["/mnt/share/${username}"];
        in
          genAttrs ["prepend_preloaders" "prepend_previewers"] (_:
            networkMounts
            |> map (mount: {
              url = "${mount}/**";
              run = "noop";
            }));
      };
    };
  };

  home = {
    packages = with pkgs.custom.scripts; [
      open-with
    ];
  };

  xdg = {
    desktopEntries = {
      yazi = {
        name = "Yazi";
        genericName = "File Manager";
        exec = "${config.home.sessionVariables.TERMINAL} yazi %f";
        type = "Application";

        categories = ["System" "FileTools" "FileManager"];

        mimeType = ["inode/directory"];

        settings = {
          Comment = "Browse files";
        };

        terminal = false;
      };
    };

    mimeApps = {
      defaultApplications = {
        "inode/directory" = "yazi.desktop";
      };
    };
  };

  wayland = {
    windowManager = {
      river-classic = {
        settings = {
          rule-add = {
            "-app-id" = {
              "'foot'" = {
                "-title" = {
                  "'Yazi: *'" = {
                    "dimensions" = "750 500";
                  };
                };
              };
            };
          };
        };
      };
    };
  };
}
