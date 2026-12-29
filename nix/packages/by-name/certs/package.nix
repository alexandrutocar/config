{
  lib,
  runCommand,
}: let
  certificates = {
    anchor = [
      {
        name = "intra.net";
        path = ./certs/anchor/internal/intra.net.pem;
      }
    ];
    server = [
      {
        name = "intra.net.internal";
        path = ./certs/server/intra.net.internal.pem;

        children = [
          {
            name = "inngest.intra.net.internal";
            path = ./certs/server/intra.net.internal/inngest.pem;
          }
          {
            name = "ollama.intra.net.internal";
            path = ./certs/server/intra.net.internal/ollama.pem;
          }
          {
            name = "proxy.intra.net.internal";
            path = ./certs/server/intra.net.internal/proxy.pem;
          }
        ];
      }
    ];
  };
in let
  mkInstallCertificates = dir: class: let
    mkInstallCertificate = dir: cert:
      ''
        mkdir -p ${dir}
        cp ${cert.path} ${dir}/${cert.name}.pem
      ''
      + lib.concatStrings (lib.mapAttrsToList
        (_: children: lib.concatMapStrings (mkInstallCertificate "${dir}/${cert.name}") children)
        (removeAttrs cert ["name" "path"]));
  in
    lib.concatStrings (lib.mapAttrsToList
      (class: certs: lib.concatMapStrings (mkInstallCertificate "${dir}/${class}") certs)
      class);
in
  runCommand "certs" {} (mkInstallCertificates "$out/etc/ssl" certificates)
