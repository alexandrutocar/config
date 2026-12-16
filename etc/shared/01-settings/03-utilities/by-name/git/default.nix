{
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.meta) getExe;
in {
  programs = {
    git = {
      enable = true;

      lfs = {
        enable = true;
      };

      config = {
        alias = {
          st = "status -sb";
          co = "checkout";
          br = "branch";
          lg = "log --oneline --graph --decorate --all";
        };

        http = {
          followRedirects = false;
          sslVerify = true;
        };

        init.defaultBranch = "main";

        color = {
          ui = "auto";
          branch = "auto";
          diff = "auto";
          status = "auto";
        };

        commit.gpgSign = true;

        gc.auto = 256;

        gpg.program = "${getExe pkgs.gnupg}";

        core = {
          editor = "${getExe config.programs.vim.package}";
          pager = "less -FRX";
          whitespace = "fix,-indent-with-non-tab,trailing-space,cr-at-eol";
        };

        credentials.helper = "cache";

        log.showSignature = true;

        merge.verifySignatures = true;

        pager.log = "less --pager=quit-if-one-screen";

        protocol.version = 2;

        tag.gpgSign = true;

        transfer.credentialsInUrl = "die";

        url = {
          "git@codeberg.org:" = {
            insteadOf = [
              "cb:"
              "codeberg:"
            ];
          };
          "git@github.com:" = {
            insteadOf = [
              "gh:"
              "github:"
            ];
          };
        };
      };
    };
  };
}
