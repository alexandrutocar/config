{
  config,
  lib,
  self,
  ...
}: let
  inherit (lib.alias) resolvers;
  inherit (lib.extra) url;
  inherit (lib.extra.cs.systemd) mkSetCredentialEncrypted;
  inherit (lib.extra.files.list) recursive;
  inherit (lib.extra.sigil) getConfig getULA shortPathToContainers toInternet;
in let
  targetConfig = getConfig target;

  containers = shortPathToContainers config;

  target = containers.porti.${mid};

  mid = "a8b775b8-23ee-449c-af49-808d47c28308";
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
                      path = "/var/lib/postgresql";
                      type = "directory";
                      copy = [{target = "bx11-524873";}];
                    }
                    {
                      path = "/var/backup/postgresql";
                      type = "directory";
                      copy = [
                        {
                          target = "bx11-524873";
                          exclude = ["miniflux.in-progress.sql.zstd"];
                        }
                      ];
                    }
                  ];
                };

                backup = {
                  bx11-524873 = {
                    transport = {
                      sftp = {
                        host = "u542221-sub5.your-storagebox.de";
                        port = 23;
                        hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIICf9svRenC/PLKIL9nk6K/pxQgoiFC41wTNvoIncOxs";
                        user = "u542221-sub5";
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
                            FBQliBiiQM2QC86GLbXHuSAAAAABAAAADAAAABAAAADuhpAMc4icJJKmVUMAAAAAAAAAAAAAAAALAAE
                            A0AAAACAAAAAAfgAgTmUR96/6+xg8TXtZwK67kZRqGaS3EMbz/k7AViNDeHoAEJcrzVyK78/HqlwGXA
                            SMLfhRfG1sMOK2UXBPmFKPkRwKg9yrExnPJIp8HoGaYPaPEldBwFqvCLNpsDTctvJn3DGKKhRuv88nX
                            VcANulLGRIT+r8PZKTbRCUQOABOAAgACwAABBIAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
                            AAAAABAAIIDGJsHXM1yx1BfrhpE5EVHP2GWWXFszqmcpflyI/bJQAAAAAAAAAAAAAAAAAAAAAAAAAAA
                            AAAAAAAAAAAAAAAAAAAAASAEAAIEAAAEAIgALASQ1BMSD7vIhQl8MtmelwJPcMZQUInWq4hEtnVSprp
                            QAAAABARoAAQALAAMEcgAAAAYAgABDABAIAAAAAAABAMvXMc25smsTteFWy80sRGxuGKY3OmUg8iwf2
                            s1HQj73ZfXjxhmOSqdVXvG4aQV+iRo3kBpGjtbp0FbPbzCZfsWhCJ3c4Bn+Qy6YSBBnzfgQfwFQC6VI
                            Aevsu3dRs5FDDxsd9/ywHQAi6zYKxhilwoJ910qORlzBPX1q3Ig4p2YnmI9ipqLz5FTl6TIvWeRqCuK
                            28Or1JzLaWf7gMz6hDUsNhP/a6OaIAUWvX9wgVqh8QqcdMh/NVn4lnTGcab3AmNO/xnHR87MivGpv2V
                            lJe7t6/KJ3u7fi7zDfSZq8fRmH71oMXr4eDMpHmfOn2i3c1dZ+Vonj07qceiFh7X2tjHsAAAAANlu8c
                            VuxR3F5TijyJ2/OCkLB07g3WoYVn4FfH6u/dD21ByECi9tveI+XyzbTBEvJUq94iXrzOWAMuW2kaHCu
                            /Ie+BbIFnGS9i1qarrPG48kPkC6D5lhSQqPJnaW4x7+FqZGML5X4krOUBp4TdbPzYQ==
                          '';
                          # cat /tmp/u542221-sub5@u542221-sub5.your-storagebox.de | systemd-creds encrypt --with-key=host+tpm2 --name=u542221-sub5@u542221-sub5.your-storagebox.de - -
                          "u542221-sub5@u542221-sub5.your-storagebox.de" = ''
                            FBQliBiiQM2QC86GLbXHuSAAAAABAAAADAAAABAAAADMUiYJrOPeXW+cIy8AAAAAAAAAAAAAAAALAAE
                            A0AAAACAAAAAAfgAgdh14GxMWvLuD0aAszIRvklDU7Fr6RUMZYCFs95IfK/EAECX7lb1vQ0y69rkA7o
                            qoUtbTA9c7Oe9//p7Qt9L3HRgCEH5DBfXRU1X6kIr5/6qf46SwuEGNnyXXLXaOyxPaCx6vJFRltftGD
                            ibsDpnph7VMF0YWjTX2cz3PAABOAAgACwAABBIAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
                            AAAAABAAIG1rANQvMa8LbCKYp5Uj/eBDgWh44xh50n1Ne3Y90/UfAAAAAAAAAAAAAAAAAAAAAAAAAAA
                            AAAAAAAAAAAAAAAAAAAAASAEAAIEAAAEAIgALASQ1BMSD7vIhQl8MtmelwJPcMZQUInWq4hEtnVSprp
                            QAAAABARoAAQALAAMEcgAAAAYAgABDABAIAAAAAAABAMvXMc25smsTteFWy80sRGxuGKY3OmUg8iwf2
                            s1HQj73ZfXjxhmOSqdVXvG4aQV+iRo3kBpGjtbp0FbPbzCZfsWhCJ3c4Bn+Qy6YSBBnzfgQfwFQC6VI
                            Aevsu3dRs5FDDxsd9/ywHQAi6zYKxhilwoJ910qORlzBPX1q3Ig4p2YnmI9ipqLz5FTl6TIvWeRqCuK
                            28Or1JzLaWf7gMz6hDUsNhP/a6OaIAUWvX9wgVqh8QqcdMh/NVn4lnTGcab3AmNO/xnHR87MivGpv2V
                            lJe7t6/KJ3u7fi7zDfSZq8fRmH71oMXr4eDMpHmfOn2i3c1dZ+Vonj07qceiFh7X2tjHsAAAAAjUJut
                            7hwZvp7Oy35OFWMV63G3F69l3LLukveIWzbxXT8PkjbHDVAkxOh7bjpgzcfFMEjbmv20F2EoOo58RUy
                            5B5Z7oLyasqz9KOQptcCAjU3LdLxyj5ltxbJvDmOXvMhuuRmiObaapK77mbZSSzxpDObC9QnqXGkBra
                            aWo3xdStfGolzh//65y0EOJBKVPZDLiCG4IXDEfnbqqpHdSDhBaih/wbECzXzX+B6EwN0lTEqOt1srJ
                            /Ss8bIvnz3WRyBm0sGi2/698tZb/WYo63bAq9rLu11D0VsIS47OcmLdli/XNZrBVk5nWQqVUHn7LmXJ
                            KNfDsblf8U2HPDhh6eutsNe4ba4cUn9rMcF1mMY9liUF40na1MWVjQKD32/eSB56vpF7qgWmVfxGXvc
                            7gA00izrHBSXs35DPpq7WPcW/VMldB7Vw+6qaoifDmvkmgLU3EutjTFQWsjLUsNzsy+LZj9YJ427oFH
                            Lmn2/LghplkHO9OntVch5eGQ6EVTJdDo8n0IpUB6mZN1mJ4tg55XXsicsVsmHnSqG+mkti72Bn1GlVh
                            STkdYWhAaK2Jv0JdstJevRmQh9pbac0TS4pXN4L29U2A3QbRSI4gbPl/gVjOfKKqsn/3mCpuF4KpBMs
                            Ds=  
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
                          ports = [
                            (targetConfig.services.miniflux.config.LISTEN_ADDR |> url.interface.fromString |> url.interface.getPort)
                          ];
                        }
                      ];

                      sourceAddresses = [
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
                    (toInternet ["ipv4" "ipv6"] {
                      allowedTraffic = [
                        {
                          protocol = "tcp";
                          ports = [80 443];
                        }
                      ];

                      sourceAddresses = with target.addresses; [
                        ipv4.address
                        ipv6.gua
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
