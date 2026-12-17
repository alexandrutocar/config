{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) genAttrs;
in {
  home = {
    packages = with pkgs; [
      feh
    ];
  };

  xdg = {
    mimeApps = {
      defaultApplications = let
        image = [
          "image/bmp"
          "image/gif"
          "image/heic"
          "image/jpeg"
          "image/png"
          "image/tiff"
          "image/webp"
          "image/x-portable-anymap"
          "image/x-portable-bitmap"
          "image/x-portable-graymap"
          "image/x-portable-pixmap"
          "image/x-tga"
        ];
      in
        genAttrs image (_: "feh.desktop");
    };
  };
}
