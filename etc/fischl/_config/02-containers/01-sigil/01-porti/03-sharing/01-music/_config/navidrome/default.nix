{
  sigil,
  pkgs,
  lib,
  self,
  ...
}: let
  inherit (lib.extra) ip;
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
}
