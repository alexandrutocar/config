_: super: {
  aurral = super.aurral.overrideAttrs (old: let
    inherit (super) fetchFromGitHub fetchPnpmDeps lib pnpm_12 nodejs_26;
    inherit (lib.meta) getExe;
  in let
    version = "3.5.2";

    src = fetchFromGitHub {
      owner = "lklynet";
      repo = "aurral";
      rev = "v${version}";
      sha256 = "sha256-IggHVRuQd2vCknU+lwCfwJL5NJ2gHvQo3g6Cw1GuxnM=";
    };

    pnpm = pnpm_12.override {
      nodejs-slim = nodejs_26;
    };
  in {
    inherit src version;

    postPatch = ''
      # One generated slskd test executable still uses an impure shebang.
      substituteInPlace .tests/download/managed-slskd.test.ts \
        --replace-fail '#!/usr/bin/env node' '#!${getExe nodejs_26}'
    '';

    pnpmDeps = fetchPnpmDeps {
      inherit (old) pname pnpmWorkspaces;

      inherit pnpm version src;

      fetcherVersion = 5;

      hash = "sha256-mxpqNMxmuPxpQVyuSGmWTmgB1t+IXxa5KrSN/3po48g=";
    };
  });
}
