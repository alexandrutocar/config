# SFTP
# ----
# Host part of the backup submodule's SFTP transport: `sftp` on the host's
# backup servers, and how a job reaches its repository over it. The target's
# account is in `./container.nix`.
{lib, ...}: let
  inherit (lib.options) mkOption;
  inherit (lib.types) attrsOf nullOr port str submodule;
in {
  # Extends the servers: declared with a type alone, so the declarations
  # merge.
  options.services.sigil.settings.backups = mkOption {
    type = attrsOf (submodule {
      options.sftp = mkOption {
        type = nullOr (submodule {
          options = {
            host = mkOption {
              type = str;
              example = "u542221.your-storagebox.de";
              description = "The SFTP server, unless a target names its own host name.";
            };

            port = mkOption {
              type = port;
              default = 22;
              example = 23;
              description = "The SFTP server's port.";
            };

            path = mkOption {
              type = str;
              example = "/home/backup";
              description = "Each target's repository on its account, unless it names its own.";
            };

            hostKey = mkOption {
              type = str;
              example = "ssh-ed25519 AAAA…";
              description = "The server's SSH host key, added to the host's known hosts.";
            };
          };
        });
        default = null;
        description = "Reach the server over SFTP.";
      };
    });
  };

  # Registration: never under mkIf.
  config.services.sigil = {
    containerModules = [./container.nix];

    backupTransports.sftp.render = {
      server,
      target,
      credentials,
    }: let
      host =
        if target.host != null
        then target.host
        else server.host;

      path =
        if target.path != null
        then target.path
        else server.path;

      # The key's credential name, as it was encrypted.
      key = "${target.user}@${host}";
    in {
      repository = "sftp:${target.user}@${host}:${path}";

      extraOptions = [
        "sftp.command='ssh ${target.user}@${host} -p ${toString server.port} -o IdentitiesOnly=yes -i ${credentials}/${key} -s sftp'"
      ];

      credentials.${key} = target.key;

      knownHosts = {
        hostNames = ["[${host}]:${toString server.port}"];
        publicKey = server.hostKey;
      };
    };
  };
}
