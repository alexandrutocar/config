{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) genAttrs;
in {
  home = {
    packages = with pkgs; [
      feh # image viewer
      mpv # media player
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

        audio = [
          "audio/aac"
          "audio/flac"
          "audio/mp4"
          "audio/mpeg"
          "audio/ogg"
          "audio/opus"
          "audio/wav"
          "audio/webm"
          "audio/x-matroska"
          "audio/x-vorbis+ogg"
          "audio/x-wav"
        ];

        video = [
          "video/3gpp"
          "video/mp4"
          "video/mpeg"
          "video/ogg"
          "video/quicktime"
          "video/webm"
          "video/x-flv"
          "video/x-matroska"
          "video/x-msvideo"
        ];
      in
        genAttrs image (_: "feh.desktop")
        // genAttrs (audio ++ video) (_: "mpv.desktop");
    };
  };
}
