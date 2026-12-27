final: prev: {
  anki = prev.anki.overrideAttrs (old: {
    env =
      old.env
      // {
        UV_FIND_LINKS =
          "${old.env.UV_FIND_LINKS},${final.python3Packages.meteorjson.dist}";
      };
  });
}
