{
  config,
  sigil,
  self,
  lib,
  ...
}: let
  inherit (lib.extra) ip url;
  inherit (lib.extra.sigil) getULA shortPathToContainers;
in let
  fischlContainers = shortPathToContainers self.nixosConfigurations.fischl.config;
in let
  serverDomain = "forge.ueuie.earth";
  serverOrigin = url.mkOrigin "https" serverDomain null;
in {
  services = {
    caddy = {
      virtualHosts = {
        ${serverOrigin} = {
          listenAddresses =
            (with sigil.self.addresses; [
              ipv4.address
              ipv6.extra.gua.forge
              ipv6.ula
            ])
            |> map ip.toCompressed;

          logFormat = ''
            output file ${config.services.caddy.logDir}/${serverDomain}.access.log
            format json
          '';

          extraConfig = let
            upstream = let
              target = fischlContainers.porti.ea3680ca-4e51-4e86-b467-7f85d573834e;
            in
              url.mkInterface (target |> getULA) 8080;
          in ''
            tls {
              issuer acme {
                email acme@ueuie.earth
                disable_http_challenge
              }
            }

            encode zstd gzip

            header {
              Strict-Transport-Security "max-age=31536000; includeSubDomains"
              X-Content-Type-Options "nosniff"
              Referrer-Policy "strict-origin-when-cross-origin"
              Permissions-Policy "interest-cohort=(), browsing-topics=()"
              -Server
            }

            @metrics {
              path /metrics
              not remote_ip private_ranges
            }
            respond @metrics 404

            request_body {
              max_size 16GiB
            }

            # Proactively block visits without any cookie on heavy pages (https://arthurbrugiere.fr/blog/2026/11/forgejo-against-ai-crawlers-with-caddy/).
            @heavy_anonymous {
            	path_regexp ^/[^/]+/[^/]+/(src/commit|src/tag|raw/commit|blame|commits|commit|archive|rss|atom|compare|graph|activity)(/|$)
            	not header_regexp Cookie (^|;\s*)session=
            }
            handle @heavy_anonymous {
            	header Content-Type "text/html; charset=utf-8"
            	respond `<!doctype html><title>Login required</title><p>History, blame and archives are only available to logged-in users. <a href="/user/login?redirect_to={http.request.uri.path}">Log in</a> or clone the repository.</p>` 401
            }

            # Check if user with cookie is logged in on heavy pages (https://arthurbrugiere.fr/blog/2026/11/forgejo-against-ai-crawlers-with-caddy/).
            @heavy path_regexp ^/[^/]+/[^/]+/(src/commit|src/tag|raw/commit|blame|commits|commit|archive|rss|atom|compare|graph|activity)(/|$)
            handle @heavy {
            	forward_auth ${upstream} {
            		uri /user/settings
            	}
              reverse_proxy ${upstream}
            }

            # Reverse Forgejo normally for the other pages.
            handle {
              reverse_proxy ${upstream}
            }
          '';
        };
      };
    };
  };
}
