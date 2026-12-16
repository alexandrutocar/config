{pkgs, ...}: {
  home = {
    packages = with pkgs; [
      castero
    ];
  };
}
