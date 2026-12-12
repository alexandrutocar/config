_: {
  programs = {
    vscodium = {
      enable = true;
    };
  };

  xdg = {
    mimeApps = {
      defaultApplications = {
        "application/x-x509-ca-cert" = "codium.desktop";
      };
    };
  };
}
