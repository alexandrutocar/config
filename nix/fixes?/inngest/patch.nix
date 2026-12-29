_: super: {
  inngest = super.inngest.overrideAttrs (old: let
    inherit (super) fetchFromGitHub fetchPnpmDeps pnpm_10;
  in let
    version = "1.60.0";

    src = fetchFromGitHub {
      owner = "inngest";
      repo = "inngest";
      tag = "v${version}";
      hash = "sha256-0Zs6SnU+Pv1r172OS7dxBd1H6wMeveKRgpdI6ThkCI0=";
    };
  in {
    inherit src version;

    pnpmDeps = fetchPnpmDeps {
      inherit (old) pname;
      inherit version src;

      pnpm = pnpm_10;
      sourceRoot = "${src.name}/ui";
      fetcherVersion = 4;
      hash = "sha256-cP+jQDbmP8drTlPKawzV3xmyGg/WLZim2iErzaTJOwg=";
    };
  });
}
