{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) git;
      };

      settings = {
        yazi = {
          plugin = {
            prepend_fetchers = let
              run = "git";
              group = run;
            in [
              {
                inherit group run;
                url = "*";
              }
              {
                inherit group run;
                url = "*/";
              }
            ];
          };
        };
        keymap = {
          mgr = {
            prepend_keymap = [
              {
                on = ["g" "r"];
                run = ''shell -- ya emit cd "$(git rev-parse --show-toplevel)"'';
                desc = "Go to the root of the git repository";
              }
            ];
          };
        };
      };
    };
  };
}
