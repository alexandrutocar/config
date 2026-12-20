{
  lib,
  python3Packages,
  writers,
  yubico-piv-tool,
}: let
  inherit (lib.attrsets) getLib;
in
  writers.writePython3Bin "nsd-dnssec-ksk" {
    libraries = with python3Packages; [cryptography dnspython pykcs11];
    makeWrapperArgs = [
      "--set-default"
      "NSD_DNSSEC_KSK_PKCS11_MODULE"
      "${getLib yubico-piv-tool}/lib/libykcs11.so"
    ];
    flakeIgnore = ["E501"];
  } (builtins.readFile ./package/nsd-dnssec-ksk.py)
