{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) piper;
      };
    };
  };
}
