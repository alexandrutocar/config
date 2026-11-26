{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.extra) ip url;
in let
  serverDomain = "mqlrkzhjt3yk27vtes7r5r3u4tczj6vxhckg3m7rhuvhyxm22hu325id.onion";
  serverOrigin = url.mkDefaultOrigin "http" serverDomain;
in let
  notesPackage = pkgs.notes.override {site = serverOrigin;};
in {
  services.caddy = {
    inherit (notesPackage.caddy) extraConfig;

    virtualHosts = {
      ${serverOrigin} = {
        listenAddresses = [
          (ip.wellKnown.ipv6.loopback |> ip.toCompressed)
        ];

        # ────────────────────────────────────────────────────────────────────────
        # NOTE: No logging!
        # ────────────────────────────────────────────────────────────────────────
        logFormat = "output discard";

        extraConfig = ''
          import ${notesPackage.caddy.importBlock}

          header {
            Permissions-Policy "accelerometer=(), camera=(), geolocation=(), microphone=()"
            Referrer-Policy "no-referrer"
            X-Frame-Options "DENY"
            X-Content-Type-Options "nosniff"
          }
        '';
      };
    };
  };
}
