# SFTP
# ----
# Host part of the backup submodule's SFTP transport: how a job reaches its
# repository over SFTP. The target's settings are in `./container.nix`.
_: {
  # Registration: never under mkIf.
  config.services.sigil = {
    containerModules = [./container.nix];

    backupTransports.sftp.render = {
      settings,
      credentials,
    }: let
      inherit (settings) host path port user;

      # The key's credential name, as it was encrypted.
      key = "${user}@${host}";
    in {
      repository = "sftp:${user}@${host}:${path}";

      extraOptions = [
        "sftp.command='ssh ${user}@${host} -p ${toString port} -o IdentitiesOnly=yes -i ${credentials}/${key} -s sftp'"
      ];

      credentials.${key} = settings.key;

      knownHosts = {
        hostNames = ["[${host}]:${toString port}"];
        publicKey = settings.hostKey;
      };
    };
  };
}
