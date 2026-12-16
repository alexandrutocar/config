_: {
  programs = {
    zathura = {
      enable = true;

      options = {
        selection-clipboard = "clipboard";
      };
    };
  };

  xdg = {
    mimeApps = {
      defaultApplications = {
        "application/pdf" = "org.pwmt.zathura.desktop";
      };
    };
  };

  wayland = {
    windowManager = {
      river = {
        settings = {
          rule-add = {
            "-app-id"."'org.pwmt.zathura'" = ["ssd" "float"];
          };
        };
      };
    };
  };
}
