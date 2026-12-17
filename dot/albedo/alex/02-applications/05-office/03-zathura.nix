{lib, ...}: let
  inherit (lib.attrsets) genAttrs;
in {
  programs = {
    zathura = {
      enable = true;

      options = {
        selection-clipboard = "clipboard";
      };
    };
  };

  xdg = {
    mimeApps = {
      # ────────────────────────────────────────────────────────────────────────
      # NOTE: The default plugins (pdf-mupdf, ps, djvu, cb) also claim images,
      #       archives and directories, which stay with their own defaults.
      # ────────────────────────────────────────────────────────────────────────
      defaultApplications = let
        document = [
          "application/epub+zip"
          "application/pdf"
          "application/postscript"
          "application/x-cbr"
          "application/x-cbz"
          "image/vnd.djvu"
        ];
      in
        genAttrs document (_: "org.pwmt.zathura.desktop");
    };
  };

  wayland = {
    windowManager = {
      river-classic = {
        settings = {
          rule-add = {
            "-app-id"."'org.pwmt.zathura'" = ["ssd" "float"];
          };
        };
      };
    };
  };
}
