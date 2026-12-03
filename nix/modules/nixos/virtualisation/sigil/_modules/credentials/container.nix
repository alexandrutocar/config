# CREDENTIAL
# ----------
# Container part of the credential module: hands the host's credential to
# the container, whose own system installs it as its credential secret.
{
  config,
  lib,
  ...
}: let
  inherit (lib.extra.files.list) recursive;
  inherit (lib.modules) mkAfter mkIf;
  inherit (lib.options) literalExpression mkOption;
  inherit (lib.types) bool nullOr path;
in let
  cfg = config.credential;
in {
  options = {
    credential = {
      enable = mkOption {
        type = bool;
        default = true;
        example = false;
        description = ''
          Whether the container has a credential secret. While enabled and
          `secret` is not set, the build warns, naming the command that
          creates one. Disable it for a container that keeps no secrets.
        '';
      };

      secret = mkOption {
        type = nullOr path;
        default = null;
        example = literalExpression "./_secret/credential.secret.encrypted";
        description = ''
          The container's systemd credential secret, encrypted for the host.
          The host passes it in, and the container installs it as
          `/var/lib/systemd/credential.secret` at boot, unless one is there
          already. Secrets for services inside are encrypted with it, inside
          the container (`systemd-creds encrypt --with-key=host`), so the host
          hands over only this one.

          Create it as root on the host the container runs on:

          ```sh
          sigil credential <mid>
          ```

          Run without a MID, it lists every container on the host still
          missing its secret, each with that line, its MID filled in.

          It encrypts with
          `services.sigil.settings.systemd.credential.secret.withKey`. The
          name stays `credential.secret`: the blob is bound to it, and
          decryption fails under any other.
        '';
      };
    };
  };

  config = mkIf (cfg.enable && cfg.secret != null) {
    modules = recursive ./_container;

    nspawn = {
      flags = mkAfter [
        "--load-credential=credential.secret:%d/credential.secret"
      ];
    };
  };
}
