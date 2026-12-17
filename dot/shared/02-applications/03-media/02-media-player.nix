{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) genAttrs;
in {
  home = {
    packages = with pkgs; [
      mpv
    ];
  };

  xdg = {
    mimeApps = {
      defaultApplications = let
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
        genAttrs (audio ++ video) (_: "mpv.desktop");
    };
  };
}
