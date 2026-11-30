_: super: let
  inherit (super.lib.asserts) assertMsg;
in let
  superPkg = super.feishin-web;
in {
  feishin-web = assert assertMsg (superPkg.version == "1.17.0") "Feishin is now ${superPkg.version}: rebase patches and update this check...";
    superPkg.overrideAttrs (old: {
      patches =
        (old.patches or [])
        ++ [
          ./patches/0001-auto-login-for-external-auth.patch
        ];
    });
}
