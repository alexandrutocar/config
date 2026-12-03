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
  inherit (lib.types) nullOr path;
in {
  options.credential = {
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

        Create it on the host, `<mid hex>` being the MID without dashes:

        ```sh
        { xxd -r -p <<< "$(systemd-id128 show <mid hex> --app-specific=d3acecba-0dad-4cdf-b8c9-381528936c58 --value)"; head -c 4096 /dev/urandom; } \
          | systemd-creds encrypt --name=credential.secret --with-key=host+tpm2 - -
        ```

        The name stays `credential.secret`: the blob is bound to it, and
        decryption fails under any other. `--with-key=host` works too, on a
        host without a TPM.
      '';
    };
  };

  config = mkIf (config.credential.secret != null) {
    modules = recursive ./_container;

    nspawn = {
      flags = mkAfter [
        "--load-credential=credential.secret:%d/credential.secret"
      ];
    };
  };
}
