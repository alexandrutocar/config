_: super: let
  inherit (super.lib.asserts) assertMsg;
in let
  superPkg = super.navidrome-unwrapped;
in {
  navidrome-unwrapped = assert assertMsg (superPkg.version == "0.64.2") "Navidrome is now ${superPkg.version}: rebase patches and update this check...";
    superPkg.overrideAttrs (old: {
      patches =
        (old.patches or [])
        ++ [
          ./patches/0001-navidrome-header-login-for-external-auth.patch
        ];
    });
}
