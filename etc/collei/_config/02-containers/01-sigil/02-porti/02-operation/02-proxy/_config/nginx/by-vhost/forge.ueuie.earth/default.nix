{
  sigil,
  self,
  lib,
  ...
}: let
  inherit (lib.extra) url;
  inherit (lib.extra.sigil) getULA shortPathToContainers;
  inherit (lib.strings) concatMapStrings;
in let
  fischlContainers = shortPathToContainers self.nixosConfigurations.fischl.config;
in {
  services = let
    logpath = "/var/log/nginx/forge.ueuie.earth-ssh.access.log";
  in {
    # Fail2Ban
    # --------
    fail2ban = {
      enable = true;
      bantime = "1h";
      bantime-increment = {
        enable = true;
        maxtime = "1w";
        overalljails = true;
      };

      jails = {
        forge-ssh = {
          filter = {
            Definition = {
              failregex = ''^\[[^]]+\] <HOST> '';
              ignoreregex = "";
            };
          };
          settings = {
            inherit logpath;

            enabled = true;

            backend = "auto";
            port = "22";
            protocol = "tcp";
            # One line per connection: more than this many in findtime is a
            # scanner or a flood, not git.
            maxretry = 20;
            findtime = "10m";
          };
        };
      };
    };

    nginx = {
      streamConfig = let
        server = let
          target = fischlContainers.porti.ea3680ca-4e51-4e86-b467-7f85d573834e;
        in
          url.mkInterface (target |> getULA) 22;

        listen =
          (with sigil.self.addresses; [
            ipv4.address
            ipv6.extra.gua.forge
          ])
          |> map (address: url.mkInterface address 22);
      in ''
        log_format forge_ssh_session '[$time_local] $remote_addr $status $bytes_sent $bytes_received $session_time';
        limit_conn_zone $binary_remote_addr zone=forge_ssh_clients:10m;

        upstream forge_ssh {
          server ${server};
        }

        server {
          listen 22;
          ${listen |> concatMapStrings (address: "listen ${address};\n")}

          # Give room for parallel git operations (per client).
          limit_conn forge_ssh_clients 4;
          access_log ${logpath} forge_ssh_session;

          proxy_pass forge_ssh;
        }
      '';
    };
  };
}
