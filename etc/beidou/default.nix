{
  config,
  lib,
  ...
}: let
  inherit (lib.extra.files.list) recursive;
  inherit (lib.lists) all any elem optionals toList;
  inherit (lib.strings) getName;
  inherit (lib.trivial) flip id;
in {
  imports = recursive ./_config;

  # HARDWARE CONFIGURATION
  # -------- -------------
  hardware.facter.reportPath = ./report.json;

  # UNFREE ALLOWLIST
  # ----------------
  nixpkgs.config.allowUnfreePredicate = let
    inherit (config.services.sigil.settings.containers.intra.c470d575-3b3e-4ac9-8ffd-dd56e196f660.evaluation.config.services) inngest;
    inherit (config.services.sigil.settings.containers.intra.d86c8e1c-2bcd-4d2f-a3b2-7962afc28a51.evaluation.config.services) ollama;
    inherit (config.hardware) nvidia;
  in let
    allowedLicenses = map (l: l.shortName or l) (
      optionals ollama.enable [lib.licenses.nvidiaCuda lib.licenses.nvidiaCudaRedist]
    );

    allowedPackages = map getName (
      config.boot.extraModulePackages # nvidia-kernel-modules
      ++ optionals inngest.enable [inngest.package]
      ++ optionals nvidia.enabled [nvidia.package]
    );
  in let
    isAllowedPackage = pkg: elem (getName pkg) allowedPackages;
    isAllowedLicense = pkg: all (license: (license.free or false) || elem (license.shortName or null) allowedLicenses) (toList (pkg.meta.license or []));
  in
    pkg: any (flip id pkg) [isAllowedPackage isAllowedLicense];
}
