{lib, ...}: let
  inherit (lib.extra.files.list) recursive;
in let
  mid = "c470d575-3b3e-4ac9-8ffd-dd56e196f660";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          intra = {
            ${mid} = {
              persistence = {
                stores = {
                  state = [
                    {
                      path = "/var/lib/inngest";
                      type = "directory";
                      copy = [];
                    }
                  ];
                };
              };

              credential = {
                secret = ./_secret/credential.secret.encrypted;
              };

              modules = recursive ./_config;
            };
          };
        };
      };
    };
  };
}
