_: super: let
  inherit (super) lib;
in let
  inherit (lib.attrsets) mapAttrs;
  inherit (lib.extra) files;
in {
  plugins = let
    plugins = files.special.yaziPlugins ./plugins;
  in
    plugins
    |> mapAttrs (name: path:
      super.writeTextFile {
        name = "${name}.yazi";
        destination = "/main.lua";
        text = builtins.readFile path;
      });
}
