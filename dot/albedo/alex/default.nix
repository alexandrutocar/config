{
  username,
  self,
  lib,
  ...
}: let
  inherit (lib.extra.files.list) recursive;
in {
  imports = recursive (self + "/dot/shared") ++ (recursive ./01-desktop-environment) ++ (recursive ./02-applications) ++ (recursive ./03-actions);

  home = {
    homeDirectory = "/home/${username}";
    stateVersion = "26.11";
    inherit username;
  };
}
