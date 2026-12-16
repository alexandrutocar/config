{pkgs, ...}: let
  kdl = pkgs.formats.kdl {
    version = 1;
  };
in {
  programs = {
    zellij = {
      enable = true;

      settings = let
        inherit (kdl.lib) node;
      in [
        (node "default_shell" null ["zsh"] {} [])
        (node "show_startup_tips" null [false] {} [])
      ];

      plugins = with pkgs.zellijPlugins; [
        zjstatus
      ];

      # ────────────────────────────────────────────────────────────────────────
      # NOTE: Certain TUIs (e.g. Yazi) break inside Zellij.
      # ────────────────────────────────────────────────────────────────────────
      enableZshIntegration = false;
    };
  };
}
