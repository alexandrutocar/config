{
  config,
  self,
  lib,
  ...
}: let
  inherit (lib.alias) resolvers;
  inherit (lib.extra.cs.systemd) mkSetCredentialEncrypted;
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getConfig getULA shortPathToContainers toInternet;
in let
  targetConfig = getConfig target;

  containers = shortPathToContainers config;

  target = containers.porti.${mid};

  mid = "ea3680ca-4e51-4e86-b467-7f85d573834e";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          porti = {
            ${mid} = {
              persistence = {
                stores = {
                  state = [
                    {
                      path = "/etc/ssh/ssh_host_ed25519_key";
                      type = "file";
                      copy = [{target = "bx11-524873";}];
                    }
                    {
                      path = "/etc/ssh/ssh_host_ed25519_key.pub";
                      type = "file";
                      copy = [{target = "bx11-524873";}];
                    }
                    {
                      path = "/var/lib/forgejo";
                      type = "directory";
                      unit = "forgejo.service";
                      copy = [
                        {
                          target = "bx11-524873";
                          exclude = [
                            "data/indexers"
                            "data/repo-archive"
                            "data/tmp"
                            "log"
                          ];
                        }
                      ];
                    }
                  ];
                };

                backup = {
                  bx11-524873 = {
                    transport = {
                      sftp = {
                        host = "u542221-sub3.your-storagebox.de";
                        port = 23;
                        hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIICf9svRenC/PLKIL9nk6K/pxQgoiFC41wTNvoIncOxs";
                        user = "u542221-sub3";
                        path = "/home/backup";
                      };
                    };

                    settings = {
                      pruneOpts = [
                        "--keep-hourly 48"
                        "--keep-daily 14"
                        "--keep-weekly 8"
                        "--keep-monthly 24"
                        "--keep-yearly 10"
                      ];

                      # Backup should not congest uplink. This is a temporary solution.
                      extraBackupArgs = ["--limit-upload 1024"];
                    };

                    service = {
                      serviceConfig = {
                        SetCredentialEncrypted = mkSetCredentialEncrypted {
                          # tr -dc 'a-f0-9' < /dev/urandom | head -c 64 | systemd-creds encrypt --with-key=host+tpm2 --name=password - -
                          "password" = ''
                            FBQliBiiQM2QC86GLbXHuSAAAAABAAAADAAAABAAAADqc31iAcBLlAVqJP0AAAAAAAAAAAAAAAALAAE
                            A8AAAACAAAAAAngAgLxOefFtDlQBLZhkxAZ8HZN2fPF+3U5ZdQcd+dqqqtEcAEPHUfwSWidclKZhyUw
                            +gGkxft4YGtIxMWvl4vB3+TN6XuXYUfkwMn1WtxOXY1YJ40X3ZIIWf8P83560TiSkQrb9cU43PWM6DS
                            7Q3GS1mxmlnxf3eS/s1BAv9LFc3rndTf+It40//cpHYXXhTLycUHRwuEKMcv1SlNtv2AE4ACAALAAAE
                            EgAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAgeV2KpKkikw+6R1h/ZrtY3Kppfji
                            JzDmjnnMVegx9jecAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABIAQAAgQAAAQAiAA
                            vuAJGu9FG/Eb+WYnnVLQXm3zjWOfik0jijrtS8Ce3x5QAAAAEBGgABAAsAAwRyAAAABgCAAEMAEAgAA
                            AAAAAEA1Q9Nxt85tUmGkPRycTFNNg4hKxomyu6kSN5zdOjY7ayDd6VguqHOJlGF4ehVVB7rmLqjWK5H
                            zBU5rG+Y7/V9nJ+7GH2WyQ9Jsz5XNw0wRW4Q5vqUPw5Lp5Sw2zXfKjHQNe7DpkGc9CPMJmSUAlKuCWs
                            HJPbGKI+gAYMxLO3Lkx/0J2Bej8AT1Ig4pZTtlIUw7IG4sF7WyoUQjI4GHoeepVkOuz+NBHEyRFd5B0
                            +1s+JqDguP/+1hbE8lDXglH1xGZQtzmmjZTO/CzyyTw4It8JbnO11EkRXT69+xE2gB1WfWhP3EGWmVO
                            4ue3atJ+wGSP+CnysQh6gpLM9qT0tOAHQAAAAB5M3voSO6YJuy9vpZNzgfroc6iVE8nSsKGJs03bY+n
                            aGsWy7WBvgRMM+Al01DZ18QP3mqxSpfGXNPqWLo1dM+MhZ6wz0Y4UDAEQKkQ5H4jXESZGtL29Xc+5vN
                            ChW97kC1VdwI4vHs1WLsN2JilYG07
                          '';
                          # cat /tmp/u542221-sub3@u542221-sub3.your-storagebox.de | systemd-creds encrypt --with-key=host+tpm2 --name=u542221-sub3@u542221-sub3.your-storagebox.de - -
                          "u542221-sub3@u542221-sub3.your-storagebox.de" = ''
                            FBQliBiiQM2QC86GLbXHuSAAAAABAAAADAAAABAAAACfR/lZILhaZkJurhQAAAAAAAAAAAAAAAALAAE
                            A8AAAACAAAAAAngAg2C7iwGPNhlRKD7x664+JZEEs9qzKqNHEYbce9PN6rYgAEEO4Qof7frY3VEwgDj
                            mDKjKUVRfcJHCe4xop9FqlvvH0jbh6e9D4KvVTcfA57Q4bVRPj4gdV479AMIjZa2JepNJ0tST72YbKy
                            oRFp8mGI2Ne9JCfij0v5Xny5L4enBKV/fpep42xCOBjKbcRP43bMEO/zJuBoWP6I2R5AE4ACAALAAAE
                            EgAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAgSwuUwwOO3FbIlO3N1xwaUD1T0u0
                            T0llbHEE9vV97VG0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABIAQAAgQAAAQAiAA
                            vuAJGu9FG/Eb+WYnnVLQXm3zjWOfik0jijrtS8Ce3x5QAAAAEBGgABAAsAAwRyAAAABgCAAEMAEAgAA
                            AAAAAEA1Q9Nxt85tUmGkPRycTFNNg4hKxomyu6kSN5zdOjY7ayDd6VguqHOJlGF4ehVVB7rmLqjWK5H
                            zBU5rG+Y7/V9nJ+7GH2WyQ9Jsz5XNw0wRW4Q5vqUPw5Lp5Sw2zXfKjHQNe7DpkGc9CPMJmSUAlKuCWs
                            HJPbGKI+gAYMxLO3Lkx/0J2Bej8AT1Ig4pZTtlIUw7IG4sF7WyoUQjI4GHoeepVkOuz+NBHEyRFd5B0
                            +1s+JqDguP/+1hbE8lDXglH1xGZQtzmmjZTO/CzyyTw4It8JbnO11EkRXT69+xE2gB1WfWhP3EGWmVO
                            4ue3atJ+wGSP+CnysQh6gpLM9qT0tOAHQAAAADLMMS915zFe2iwAWINsTY8n4tQbyX6+/wehbF26FBy
                            3WjvrNO34NaQW0M+Y2JvNeHRWG0J15HX9RSe4/7hQEAaFS2aSNslUZCDVup9xWk1NqBTfY/+x9sW3rq
                            awYzKVwBshfzDVDXBmBVtjed6ODsFi3PxRjWqtB+OxmEuOYpVPnLhPlVQAX4flvm0v/1WUkGdcygzBU
                            xQ6gmTrPiKB2UouYXO3msNIlPwfw1IqTdaXJGz6R+cVIg+8TkdhpbovJBufTKSRQI95e/Ft4y+HabH4
                            ke3InN6cv3S1yWfhHYO4Q/fmPDIarlId5Uyk1w8T6HadKSdf1JOe/a4AcV+O/To4oeHbMdXlwNpPTbc
                            S3CyVtYBul6NZI5ykR7pIGJw1hpH3wA+IUegiJR4ZM6REJYpbDbdoCKxPZX1ZFkfFuC0AWaAASq672u
                            V8rMpcP4uvTWDGRAs1BII6dpzQfVjLtxiZj7HZoI6DGA2GwxyTs3o/k7MoR8r2N7+pe8KwhTnMkNtxN
                            c5Ekwh8JNSigTW5MWZDu4LYUWCMF4LxaT/lGgwywD7AKNctd2a2sRADQAsXaitc15efo8lO9QsUgd5+
                            P2nYcJcRohnwiA8gstGqKWS6DTkqjaAlTOTHly7nk1QWA==
                          '';
                        };
                      };
                    };
                  };
                };
              };

              credential = {
                secret = ./_secret/credential.secret.encrypted;
              };

              addresses = {
                ipv4 = {
                  enable = true;
                };
              };

              modules = recursive ./_config;

              rules = {
                networkTraffic = let
                  colleiContainers = shortPathToContainers self.nixosConfigurations.collei.config;
                in {
                  incoming = [
                    {
                      destinationAddresses = [(target |> getULA)];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports =
                            [
                              targetConfig.services.forgejo.settings.server.HTTP_PORT
                            ]
                            ++ targetConfig.services.openssh.ports;
                        }
                      ];

                      sourceAddresses = [(colleiContainers.porti.c8ac5cd5-7563-4e68-9dce-68bb11224eab |> getULA)];
                    }
                  ];
                  outgoing = [
                    {
                      destinationAddresses = resolvers.cloudflare.block-malware-and-adult-content.ipv4;
                      allowedTraffic = [
                        {
                          protocol = "udp";
                          ports = [53];
                        }
                        {
                          protocol = "tcp";
                          ports = [53];
                        }
                      ];
                      sourceAddresses = [target.addresses.ipv4.address];
                    }
                    (toInternet ["ipv4"] {
                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [
                            22 # SSH (push-mirrors)
                            443 # HTTPS (web-hooks)
                          ];
                        }
                      ];
                      sourceAddresses = with target.addresses; [ipv4.address];
                    })
                    {
                      destinationAddresses = let
                        colleiContainers = shortPathToContainers self.nixosConfigurations.collei.config;
                      in
                        with colleiContainers.porti;
                          [
                            c8ac5cd5-7563-4e68-9dce-68bb11224eab
                          ]
                          |> map getULA;

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [
                            443
                          ];
                        }
                      ];

                      sourceAddresses = with target.addresses; [ipv6.ula];
                    }
                  ];
                };
              };
            };
          };
        };
      };
    };
  };
}
