{pkgs, ...}: {
  programs = {
    obsidian = {
      enable = true;

      package = pkgs.obsidian.override {
        electron = pkgs.electron_43;
      };
    };
  };
}
