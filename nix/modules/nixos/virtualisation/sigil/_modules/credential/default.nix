# CREDENTIAL
# ----------
# Host part of the credential module: passes each container's
# `credential.secret` into its nspawn unit, encrypted for the host.
{
  config,
  lib,
  ...
}: let
  inherit (lib.attrsets) listToAttrs nameValuePair;
  inherit (lib.extra.sigil) containerList;
  inherit (lib.lists) filter;
  inherit (lib.modules) mkIf mkMerge;

  cfg = config.services.sigil;
in {
  config = mkMerge [
    # Registration: never under mkIf.
    {
      services = {
        sigil = {
          containerModules = [./container.nix];
        };
      };
    }

    (mkIf cfg.enable {
      systemd.services =
        containerList config
        |> filter (container: container.credential.secret != null)
        |> map (container:
          nameValuePair "systemd-nspawn@${container.mid}" {
            serviceConfig = {
              LoadCredentialEncrypted = [
                "credential.secret:${container.credential.secret}"
              ];
            };
          })
        |> listToAttrs;
    })
  ];
}
