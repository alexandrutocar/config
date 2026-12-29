{pkgs, ...}: {
  services.caddy = {
    package = pkgs.caddy.withPlugins {
      plugins = [
        "github.com/greenpau/caddy-security@v1.7.0"
      ];

      hash = "sha256-QzZTkd7g6L7huRcBq+Gs6mu+poW9L30iilbTFpiCHHw=";
    };
  };
}
