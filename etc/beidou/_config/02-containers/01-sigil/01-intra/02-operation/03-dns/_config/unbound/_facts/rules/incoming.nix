{
  containers,
  lib,
  ...
}: let
  inherit (lib.alias) radii;
  inherit (lib.attrsets) attrValues;
  inherit (lib.extra.sigil) getULA;
in let
  allowedContainers =
    (with containers.intra; [
      b6cab864-64cc-454d-8647-30348af279da # automation/connections
      fe616e36-c9d0-4ba9-8938-436e75ef0dc0 # sharing/runners
    ])
    |> map getULA;

  allowedHosts =
    # ────────────────────────────────────────────────────────────────────────
    # NOTE: Allow requests from every host of the site (radii's overlay),
    #       devices included.
    # ────────────────────────────────────────────────────────────────────────
    attrValues radii.site |> map (h: h.hostAddress);
in
  allowedContainers ++ allowedHosts
