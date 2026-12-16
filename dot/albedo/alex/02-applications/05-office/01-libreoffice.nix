{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) genAttrs;
in {
  home = {
    packages = with pkgs; [
      libreoffice
    ];
  };

  # ────────────────────────────────────────────────────────────────────────
  # NOTE: Writer also claims text/plain and Draw claims application/pdf.
  #       Those stay with Codium and zathura.
  # ────────────────────────────────────────────────────────────────────────
  xdg = {
    mimeApps = {
      defaultApplications = let
        documents = [
          "application/msword"
          "application/rtf"
          "application/vnd.oasis.opendocument.text"
          "application/vnd.oasis.opendocument.text-template"
          "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
          "application/vnd.openxmlformats-officedocument.wordprocessingml.template"
        ];

        spreadsheets = [
          "application/vnd.ms-excel"
          "application/vnd.oasis.opendocument.spreadsheet"
          "application/vnd.oasis.opendocument.spreadsheet-template"
          "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
          "application/vnd.openxmlformats-officedocument.spreadsheetml.template"
          "text/csv"
          "text/tab-separated-values"
        ];

        presentations = [
          "application/vnd.ms-powerpoint"
          "application/vnd.oasis.opendocument.presentation"
          "application/vnd.oasis.opendocument.presentation-template"
          "application/vnd.openxmlformats-officedocument.presentationml.presentation"
          "application/vnd.openxmlformats-officedocument.presentationml.template"
        ];

        drawings = [
          "application/vnd.oasis.opendocument.graphics"
          "application/vnd.oasis.opendocument.graphics-template"
          "application/vnd.visio"
        ];
      in
        genAttrs presentations (_: "impress.desktop")
        // genAttrs documents (_: "writer.desktop")
        // genAttrs drawings (_: "draw.desktop")
        // genAttrs spreadsheets (_: "calc.desktop");
    };
  };
}
