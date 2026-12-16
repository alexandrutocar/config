{pkgs, ...}: {
  programs = {
    yazi = {
      plugins = {
        inherit (pkgs.yaziPlugins) starship;
      };
    };
  };

  environment.systemPackages = with pkgs; [
    starship
  ];
}
