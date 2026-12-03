{lib, ...}: let
  inherit (lib.extra.files.list) recursive;
in let
  mid = "e9bfbfa6-25f7-4632-a26f-7b2391cc61df";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          intra = {
            ${mid} = {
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
