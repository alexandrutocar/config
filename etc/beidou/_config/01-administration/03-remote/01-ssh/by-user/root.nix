{config, ...}: let
  user.name = "root";
in {
  users.users = {
    ${user.name} = {
      extraGroups = [
        config.users.groups.ssh.name
      ];

      openssh = {
        authorizedKeys.keys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE0Hozax7+poMyiZ/CNOalddizu6x/mhMZd/TThnCFQ4 alex@albedo"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICNZ7ciTj+WEKG/ZogN+SVhHPsEKv03fTZgET3u8IDqq root@fischl"
        ];
      };
    };
  };
}
