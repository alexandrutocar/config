{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) genAttrs;
in {
  programs = {
    thunderbird = {
      enable = true;

      profiles = {
        alex = {
          isDefault = true;

          settings = {
            "mail.openpgp.fetch_pubkeys_from_gnupg" = true;
            "mail.openpgp.allow_external_gnupg" = true;
            "mail.openpgp.remind_encryption_possible" = true;
          };
        };
      };
    };
  };

  xdg = {
    mimeApps = {
      defaultApplications = genAttrs [
        "message/rfc822"
        "x-scheme-handler/mailto"
      ] (_: "thunderbird.desktop");
    };
  };

  home = {
    packages = with pkgs; [
      gpgme
    ];
  };
}
