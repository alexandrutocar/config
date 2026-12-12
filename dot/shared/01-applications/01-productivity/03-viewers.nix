{pkgs, ...}: {
  home = {
    packages = with pkgs; [
      feh # some picture formats
      mpv # couple media formats
    ];
  };
}
