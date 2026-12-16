pkgs:
pkgs.custom.writeShell "open-with" {
  inputs = with pkgs; [coreutils gawk glib libnotify];
  text = builtins.readFile ./script.bash;
}
