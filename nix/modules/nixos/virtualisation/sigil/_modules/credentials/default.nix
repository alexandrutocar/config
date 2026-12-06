# CREDENTIAL
# ----------
# Host part of the credential module: passes each container's `credential.secret`
# into its nspawn unit, encrypted for the host, and warns about containers still
# missing one, naming the command that creates it.
{
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (lib.attrsets) listToAttrs nameValuePair;
  inherit (lib.extra.sigil) containerList;
  inherit (lib.lists) filter;
  inherit (lib.modules) mkIf mkMerge;
  inherit (lib.options) mkOption;
  inherit (lib.strings) concatMapStringsSep;
  inherit (lib.types) enum;

  cfg = config.services.sigil;

  # This host's containers and whether each has its secret: "missing",
  # "set" or "disabled". Built in, so `sigil credential` knows which MIDs
  # belong here and which still need a secret.
  credentialStates =
    containerList config
    |> concatMapStringsSep "\n" (container: let
      state =
        if !container.credential.enable
        then "disabled"
        else if container.credential.secret == null
        then "missing"
        else "set";
    in "${container.group} ${container.mid} ${state}");

  # `sigil credential` lists the containers still missing a secret, each
  # with the line that creates it. `sigil credential <mid>` creates one and
  # prints it encrypted for this host; any unique start of the MID will do.
  # The plain secret never touches the disk: it is piped straight into
  # systemd-creds. Its first 16 bytes are the container's app-specific
  # machine ID, as systemd expects of a credential secret.
  sigil = pkgs.writeShellApplication {
    name = "sigil";
    runtimeInputs = [pkgs.coreutils pkgs.systemd];
    text = ''
      host=${config.networking.hostName}

      containers=$(cat <<'CONTAINERS'
      ${credentialStates}
      CONTAINERS
      )

      usage() {
        echo "usage: sigil credential [<mid>]" >&2
        exit 2
      }

      credential_list() {
        local group mid state missing=0
        while read -r group mid state; do
          if [ "$state" = missing ]; then
            echo "$group/$mid: sigil credential $mid > credential.secret.encrypted"
            missing=1
          fi
        done <<< "$containers"
        if [ "$missing" -eq 0 ]; then
          echo "Every container on $host that needs a credential secret has one."
        fi
      }

      credential_create() {
        local mid matches=()
        while read -r _ mid _; do
          if [[ $mid == "$1"* ]]; then
            matches+=("$mid")
          fi
        done <<< "$containers"

        if [ "''${#matches[@]}" -eq 0 ]; then
          echo "sigil credential: no container on $host has a MID starting with $1" >&2
          exit 1
        fi
        if [ "''${#matches[@]}" -gt 1 ]; then
          echo "sigil credential: $1 matches more than one container on $host: ''${matches[*]}" >&2
          exit 1
        fi

        if [ "$(id -u)" -ne 0 ]; then
          echo "sigil credential: needs root, to encrypt with the host's key" >&2
          exit 1
        fi

        {
          systemd-id128 show "''${matches[0]//-/}" --app-specific=d3acecba-0dad-4cdf-b8c9-381528936c58 --value \
            | tr a-f A-F | tr -d '\n' | basenc --base16 --decode
          head -c 4096 /dev/urandom
        } | systemd-creds encrypt --name=credential.secret --with-key=${cfg.settings.systemd.credential.secret.withKey} - -
      }

      [ $# -ge 1 ] || usage
      case $1 in
        credential)
          shift
          case $# in
            0) credential_list ;;
            1) credential_create "$1" ;;
            *) usage ;;
          esac
          ;;
        *) usage ;;
      esac
    '';
  };
in {
  options = {
    services.sigil.settings.systemd.credential.secret = {
      withKey = mkOption {
        type = enum ["auto" "host" "tpm2" "host+tpm2"];
        default = "auto";
        example = "host+tpm2";
        description = ''
          The key `sigil credential` encrypts new credential secrets with
          (`systemd-creds encrypt --with-key=`). `auto` lets systemd decide on
          the host: the TPM2 key as well, when it finds a TPM2 device, the host
          key alone otherwise. Pin `host+tpm2` to refuse silently falling back
          to the host key. Secrets made before keep the key they were made with.
        '';
      };
    };
  };

  config = mkMerge [
    # Registration: never under mkIf.
    {
      services.sigil.containerModules = [./container.nix];
    }

    (mkIf cfg.enable {
      environment.systemPackages = [sigil];

      systemd.services =
        containerList config
        |> filter (container: container.credential.enable && container.credential.secret != null)
        |> map (container:
          nameValuePair "systemd-nspawn@${container.mid}" {
            serviceConfig = {
              LoadCredentialEncrypted = [
                "credential.secret:${container.credential.secret}"
              ];
            };
          })
        |> listToAttrs;

      # Out of band: the secret has to be encrypted on this host, with its
      # key, so sigil only says how.
      warnings =
        containerList config
        |> filter (container: container.credential.enable && container.credential.secret == null)
        |> map (
          container: ''
            sigil: ${container.group}/${container.mid} has no credential.secret. Create it as root on ${config.networking.hostName}:

              sigil credential ${container.mid} > credential.secret.encrypted

            then set its credential.secret to that file, or credential.enable = false if it needs none.''
        );
    })
  ];
}
