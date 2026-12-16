{lib, ...}: let
  inherit (lib.attrsets) genAttrs;
in {
  programs = {
    vscodium = {
      enable = true;
    };
  };

  xdg = {
    mimeApps = {
      defaultApplications = let
        certificate = [
          "application/x-x509-ca-cert"
        ];
      in
        genAttrs (certificate ++ ["text/plain"]) (_: "codium.desktop");
    };
  };
}
