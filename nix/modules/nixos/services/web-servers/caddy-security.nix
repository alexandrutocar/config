{
  config,
  lib,
  ...
}: let
  cfg = config.services.caddy.securityConfig;
in {
  options = let
    inherit (lib.options) mkOption;
    inherit (lib.types) lines;
  in {
    services.caddy.securityConfig = mkOption {
      type = lines;
      default = "";
    };
  };

  config = lib.mkIf (cfg != "") {
    services.caddy.globalConfig = ''
      security {
        ${cfg}
      }
    '';
  };
}
