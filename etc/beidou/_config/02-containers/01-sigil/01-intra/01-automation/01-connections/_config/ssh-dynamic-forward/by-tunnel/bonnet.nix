{
  config,
  lib,
  ...
}: let
  inherit (lib.extra.cs.systemd) credentialsDirectory mkSetCredentialEncrypted;
  inherit (lib.strings) removeSuffix;
in let
  sshDynamicForwardSystemdService = removeSuffix ".service" config.services.ssh-dynamic-forward.tunnels.bonnet.serviceName;
in {
  systemd = {
    services = {
      ${sshDynamicForwardSystemdService} = {
        serviceConfig = {
          SetCredentialEncrypted = mkSetCredentialEncrypted {
            # (umask 077; dir=$(mktemp -d -p "${XDG_RUNTIME_DIR:-/dev/shm}"); trap 'rm -rf "$dir"' EXIT; ssh-keygen -q -t ed25519 -N '' -C 'alex@beidou' -f "$dir/key" && systemd-creds encrypt --with-key=host --name=id_ed25519 "$dir/key" - && cat "$dir/key.pub" >&2)
            id_ed25519 = ''
              Whxqht+dQJax1aZeCGLxmiAAAAABAAAADAAAABAAAAB/mEJM9pCRiR1Xf6sAAAAAdQgA3ppWbBvTPC7
              3ISfD+wnZ44XPCw6JL9smqZrWJqyCv5oVU6Wl0qR7mHE8GEx84djSW6O6HYafrQaxT05eHV0/DcaAfL
              Pjzm/1D+Xggjlin6I71zd7DnhclG7z4hW28yLJGmkAZBH3xb1Xy4JJsdCyC81pIXobk+Fb4NBMvcKct
              WtZYM3ZYghzFQojSihQ/5DXi5CRBYBZ8i7+bFoVbLy8KaNIAgi4ee+FT5h45/vjV/R6mvcqijYvjrrG
              pZjZA4R6FA+ef1RuQpci76NKIv746I4jZUvvPsEOs8d9v737sn7/4GIKFaOXuYw9rS2NLYyutyIGxDM
              3QNkoSrevy1kFWSwJbkEV14rAloUuITeuNItjcLltBPbF9sF5LiD38uCgCxn+QePVIyGZK2jofmqxZx
              GI++Zy26cOHBlk21QKKUwcRK0XxWiOobSblLB3iiJM0tiA/NK+y3+35vY2dtNiB7e4Zr0a/96Ywt3+p
              khvQZ704fcJnSqjXF2h1iiXUPjYMlgMv5DAIF40mvshh4ignqpg677jHhcwotJDl3t0eM9DczeWQRhx
              Ntkh7+E837NdXESMQE7tY0vpbwGu
            '';
          };
        };
      };
    };
  };

  services = {
    ssh-dynamic-forward = {
      tunnels = {
        bonnet = {
          knownHosts = "login-stud.informatik.uni-bonn.de ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBpukn0zkZZ8Gw3fFIT/Gjh04B1B4/TbkVRUVWsvWp7j";
          hostName = "login-stud.informatik.uni-bonn.de";

          user = "tocara1";
          listen = {
            address = "localhost";
            port = 1080;
          };
          settings = {
            IdentityFile = "${credentialsDirectory sshDynamicForwardSystemdService}/id_ed25519";
          };
        };
      };
    };
  };
}
