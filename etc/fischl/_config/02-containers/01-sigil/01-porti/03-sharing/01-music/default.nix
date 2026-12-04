{
  config,
  lib,
  self,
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

  mid = "d48613b3-adb4-41a6-9433-129b925a5a6b";
in {
  services = {
    sigil = {
      settings = {
        containers = {
          porti = {
            ${mid} = {
              persistence = {
                stores = {
                  blobs = [
                    {
                      path = "/var/lib/navidrome/libraries";
                      type = "directory";
                      copy = [{target = "bx11-524873";}];
                    }
                    {
                      path = "/var/cache/navidrome";
                      type = "directory";
                      copy = [];
                    }
                  ];

                  state = [
                    {
                      path = "/var/lib/navidrome";
                      type = "directory";
                      copy = [{target = "bx11-524873";}];
                    }
                  ];
                };

                backup = {
                  bx11-524873 = {
                    transport = {
                      sftp = {
                        host = "u542221-sub4.your-storagebox.de";
                        port = 23;
                        hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIICf9svRenC/PLKIL9nk6K/pxQgoiFC41wTNvoIncOxs";
                        user = "u542221-sub4";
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
                            FBQliBiiQM2QC86GLbXHuSAAAAABAAAADAAAABAAAADpCBIwuxWAd+kxkJoAAAAAAAAAAAAAAAALAAE
                            A8AAAACAAAAAAngAgXQfqsHt0QBhpVNJrMtCXqJyocl+6nU+V3pKghlHpbZ0AECr5XOYQeNDPZ0DbYQ
                            HQTwQuj4Gfp8f/YNDKFW+UoL1/XLANERMmHzXfqqn5m8YwhPIUrPJzNXnfzkLl9/QPP2xEMUm5p94wZ
                            iZVah8dDN75U0zJZkv5PuaZuAbRUOZ7OPcqAOj0ZcI0zCm6hDRGPdK5+iqaIXljcmWWAE4ACAALAAAE
                            EgAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAgi8avFyYs6YsbeyC5Cz477mo3RzF
                            1BSsGBxtxy0QAkWcAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABIAQAAgQAAAQAiAA
                            vuAJGu9FG/Eb+WYnnVLQXm3zjWOfik0jijrtS8Ce3x5QAAAAEBGgABAAsAAwRyAAAABgCAAEMAEAgAA
                            AAAAAEA1Q9Nxt85tUmGkPRycTFNNg4hKxomyu6kSN5zdOjY7ayDd6VguqHOJlGF4ehVVB7rmLqjWK5H
                            zBU5rG+Y7/V9nJ+7GH2WyQ9Jsz5XNw0wRW4Q5vqUPw5Lp5Sw2zXfKjHQNe7DpkGc9CPMJmSUAlKuCWs
                            HJPbGKI+gAYMxLO3Lkx/0J2Bej8AT1Ig4pZTtlIUw7IG4sF7WyoUQjI4GHoeepVkOuz+NBHEyRFd5B0
                            +1s+JqDguP/+1hbE8lDXglH1xGZQtzmmjZTO/CzyyTw4It8JbnO11EkRXT69+xE2gB1WfWhP3EGWmVO
                            4ue3atJ+wGSP+CnysQh6gpLM9qT0tOAHQAAAACcsQX0i6v990CGmMNPMb2p5kRjNtEhWw0Q03/ukrEm
                            gMFbLSP4xnEYS09ENaqb2jKekOwweDn5NlCtja20cG3JOolNFLY6RXnui+bdTOhcfDlcytSHX5CypjG
                            aINI6c0Ge8bZRbbXKOj26Cs2ir3Yv
                          '';
                          # cat /tmp/u542221-sub4@u542221-sub4.your-storagebox.de | systemd-creds encrypt --with-key=host+tpm2 --name=u542221-sub4@u542221-sub4.your-storagebox.de - -
                          "u542221-sub4@u542221-sub4.your-storagebox.de" = ''
                            FBQliBiiQM2QC86GLbXHuSAAAAABAAAADAAAABAAAABFnnOmY+A0oOAwe5cAAAAAAAAAAAAAAAALAAE
                            A8AAAACAAAAAAngAgvYkj9A/WhmrPetdUM4ZQLKkY20ZKzkzrgZetRwImORoAEJBy+TJVljBh0LEr2k
                            ER9M+P3Jhn0bpqdEsvaG4pAk4m+VxlivzWtwS9XZYssYZKBD5siTmAKsokjvCm3+jSP9rCFdgNOZAeb
                            Ui9w3E5TgsZbr6At2P2HYaVTIFdoeyvDVd9ly4kwpAoGWuL/wk3vRJmM3vL0nql6GkgAE4ACAALAAAE
                            EgAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAgmihc2xjlaEXmvxNyvDVkH6J3nra
                            a93ugFrmTyoQNGEYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABIAQAAgQAAAQAiAA
                            vuAJGu9FG/Eb+WYnnVLQXm3zjWOfik0jijrtS8Ce3x5QAAAAEBGgABAAsAAwRyAAAABgCAAEMAEAgAA
                            AAAAAEA1Q9Nxt85tUmGkPRycTFNNg4hKxomyu6kSN5zdOjY7ayDd6VguqHOJlGF4ehVVB7rmLqjWK5H
                            zBU5rG+Y7/V9nJ+7GH2WyQ9Jsz5XNw0wRW4Q5vqUPw5Lp5Sw2zXfKjHQNe7DpkGc9CPMJmSUAlKuCWs
                            HJPbGKI+gAYMxLO3Lkx/0J2Bej8AT1Ig4pZTtlIUw7IG4sF7WyoUQjI4GHoeepVkOuz+NBHEyRFd5B0
                            +1s+JqDguP/+1hbE8lDXglH1xGZQtzmmjZTO/CzyyTw4It8JbnO11EkRXT69+xE2gB1WfWhP3EGWmVO
                            4ue3atJ+wGSP+CnysQh6gpLM9qT0tOAHQAAAAAboSlhy7WOsV4pV1MHGYGlRF4Kd4S6GbIgEwIrvip5
                            vjH/GZIPA5r1D/4F9qKbPq5zMPMlGFrTSDYHMNTaRKYKQZxj0tz+b2eG/MPgbWSPwL2PhGZ+arNbki6
                            /SDf2d1oD4mzAJD5X3TqwfK+pFPVmP3qKHmN5YBfgLTAfX5ybn2KVWu2HOOfG9TbJaZfv1nQrgdj/eM
                            vf771THocBzgi5GW1y8NnAG0ZPoAs+Z9o7GEh3uuHiGKZlXKRGDBZpthPAuLPia4bdPR9WLCM43yGhI
                            G5hjhuAqS7fH/QnxY7yl+siG7e7fMtZ7eBto7tN5n7vUFrrMeDmW+JmIXS+6aI3PIC9LcJ4d7yRjY8Z
                            Q2fLfSBBjmL2bUVlMlELvzLbdoAfiXTERmVH4B7PtNCHsANvt9z1i9gUDKX8Ek2GQ4PxR1+MMhWvCQU
                            md0QI2eigCZ98JirzuCyjn5+eLQejp91Etfbz8+DO7QHUZubPJwT9YHq1lmRfMVGEmi+mHKUEDUtG+V
                            vAomHSl6fBxnqaMArqd+1WQALJ+TOQD7qIUuIJx0wHPaWTxp+NbkyQ4iQOHsk//dAVx/maj5GLC8h47
                            e+UITlVzOAyk/hmRxMi9f1ZB5SvzsHR3O9msQ1PKPhAYw==         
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
                  beidouContainers = shortPathToContainers self.nixosConfigurations.beidou.config;
                  colleiContainers = shortPathToContainers self.nixosConfigurations.collei.config;
                in {
                  incoming = [
                    {
                      destinationAddresses = [(target |> getULA)];

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [
                            targetConfig.services.navidrome.settings.Port
                          ];
                        }
                      ];

                      sourceAddresses = [
                        (beidouContainers.intra.e079b57e-4727-4408-8c33-39abaae975d9 |> getULA)
                        (colleiContainers.porti.c8ac5cd5-7563-4e68-9dce-68bb11224eab |> getULA)
                      ];
                    }
                  ];
                  outgoing = [
                    {
                      destinationAddresses = resolvers.cloudflare.block-malware-and-adult-content.ipv4;

                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [53];
                        }
                        {
                          protocol = "udp";
                          ports = [53];
                        }
                      ];

                      sourceAddresses = [
                        target.addresses.ipv4.address
                      ];
                    }
                    (toInternet ["ipv4"] {
                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [443];
                        }
                      ];

                      sourceAddresses = with target.addresses; [
                        ipv4.address
                      ];
                    })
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
