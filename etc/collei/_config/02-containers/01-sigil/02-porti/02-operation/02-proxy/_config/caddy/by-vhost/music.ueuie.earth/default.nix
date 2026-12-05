{
  config,
  sigil,
  pkgs,
  lib,
  self,
  ...
}: let
  inherit (lib.extra) ip url;
  inherit (lib.extra.sigil) getULA shortPathToContainers;
in let
  fischlContainers = shortPathToContainers self.nixosConfigurations.fischl.config;
in let
  serverDomain = "music.ueuie.earth";
  serverOrigin = url.mkOrigin "https" serverDomain null;
in {
  services = {
    caddy = {
      securityConfig = ''
        authentication portal music-portal {
          crypto default token lifetime 3600
          enable identity provider Guard
          cookie insecure off
          cookie domain ${serverDomain}
          trust login redirect uri domain exact ${serverDomain} path prefix /
          trust logout redirect uri domain exact ${serverDomain} path exact /
          transform user {
            match realm Guard
            action add role authp/user
          }
        }

        authorization policy music-policy {
          set auth url /caddy-security/oauth2/Guard
          allow roles authp/user
          inject header "X-Auth-User" from userinfo|preferred_username
        }
      '';

      virtualHosts = {
        ${serverOrigin} = {
          listenAddresses =
            (with sigil.self.addresses; [
              ipv4.address
              ipv6.gua
            ])
            |> map ip.toCompressed;

          logFormat = ''
            output file ${config.services.caddy.logDir}/${serverDomain}.access.log
            format json
          '';

          extraConfig = let
            settings = pkgs.writeTextDir "settings.js" ''
              "use strict";
              ${lib.concatMapAttrsStringSep "\n" (name: value: ''window.${name} = "${value}";'') {
                SERVER_NAME = "Music";
                SERVER_TYPE = "navidrome";
                SERVER_URL = serverOrigin;
                SERVER_LOCK = "true";
                EXTERNAL_AUTH = "true";
                EXTERNAL_AUTH_LOGOUT_URL = "/caddy-security/whoami/logout";
                ANALYTICS_DISABLED = "true";

                # Appearance
                # ----------
                FS_GENERAL_LANGUAGE = "de";
              }}
            '';
            upstream = let
              target = fischlContainers.porti.d48613b3-adb4-41a6-9433-129b925a5a6b;
            in
              url.mkInterface (target |> getULA) 8080;
          in ''
            tls {
              issuer acme {
                email acme@ueuie.earth
                disable_http_challenge
              }
            }

            request_header -X-Auth-User

            route {
              encode

              route /caddy-security/* {
                # End the Pocket ID session, then let caddy-security clear its cookies.
                @sso_logout path /caddy-security/whoami/logout
                redir @sso_logout "https://guard.ueuie.earth/api/oidc/end-session?id_token_hint={http.request.cookie.POCKETID_ID_TOKEN}&post_logout_redirect_uri=https%3A%2F%2Fmusic.ueuie.earth%2Fcaddy-security%2Foauth2%2FGuard%2Flogout%3Fredirect_uri%3Dhttps%253A%252F%252Fmusic.ueuie.earth%252F" 302

                # These routes should never be used or accidentally redirected to.
                @unused not path /caddy-security/oauth2/* /caddy-security/assets/* /caddy-security/logout* /caddy-security/login*
                respond @unused 404

                authenticate with music-portal
              }

              # Open: Subsonic apps (and Feishin's streams/covers)
              @open path /rest/*
              reverse_proxy @open ${upstream}

              respond /app/* 404

              authorize with music-policy

              @navidrome path /auth/* /api/*
              reverse_proxy @navidrome ${upstream} {
                header_up Cookie "AUTHP_[A-Z_]+=[^;]*(; )?" ""
              }

              route /settings.js {
                header Cache-Control no-store
                root * ${settings}
                file_server
              }

              root * ${pkgs.feishin-web}
              try_files {path} /index.html
              file_server
            }
          '';
        };
      };
    };
  };
}
