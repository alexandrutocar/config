{
  sigil,
  pkgs,
  lib,
  self,
  ...
}: let
  inherit (lib.alias) radii;
  inherit (lib.extra) ip url;
  inherit (lib.extra.sigil) getULA shortPathToContainers;
  inherit (lib.modules) mkMerge;
in let
  colleiContainers = shortPathToContainers self.nixosConfigurations.collei.config;
in {
  services = {
    navidrome = let
      package = pkgs.navidrome.withPlugins (
        plugins:
          with plugins; [
            listenbrainz-daily-playlist
          ]
      );
    in {
      inherit package;

      enable = true;

      settings = mkMerge [
        {
          CacheFolder = "/var/cache/navidrome";
          DataFolder = "/var/lib/navidrome";
          Address = sigil.self |> getULA |> ip.toURIHost;
          Port = 8080;
        }
        {
          MusicFolder = "/var/lib/navidrome/libraries/share/music";
          DefaultLanguage = "de";
          AlbumPlayCountMode = "normalized";
          EnableInsightsCollector = false;
        }
        {
          EnableUserEditing = false;
          ExtAuth = {
            TrustedSources = colleiContainers.porti.c8ac5cd5-7563-4e68-9dce-68bb11224eab |> getULA |> ip.toCIDR;
            UserHeader = "X-Auth-User";
          };
        }
        {
          EnableSharing = true;
          ShareURL = "https://music.ueuie.earth";
        }
        {
          EnableTranscodingConfig = false;

          Prometheus.Enabled = false;
          Jellyfin.Enabled = false;

          Inspect.Enabled = false;
        }
      ];
    };
  };

  systemd = {
    services = {
      navidrome = {
        environment = let
          proxy = let
            interface = url.mkInterface address port;

            address = radii.site.fischl.hostAddress |> ip.toCompressed;

            port = 8888;
          in {
            inherit interface address port;

            url = url.interface.toOrigin "http" interface |> url.origin.toString;
          };
        in {
          HTTPS_PROXY = proxy.url;
          HTTP_PROXY = proxy.url;
          NO_PROXY = "localhost,127.0.0.1,::1";
        };
      };
    };
  };
}
