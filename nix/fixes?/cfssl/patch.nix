_: super: {
  cfssl = super.cfssl.overrideAttrs (_: let
    version = "1.7.2";
  in {
    inherit version;

    src = super.fetchFromGitHub {
      owner = "cloudflare";
      repo = "cfssl";
      rev = "v${version}";
      sha256 = "sha256-zieA/+YcRN6a2UMXIxd67HF1LFqb4PEH+FxwgyAJin0=";
    };
  });
}
