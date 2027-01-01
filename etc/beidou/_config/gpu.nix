_: {
  services = {
    xserver = {
      videoDrivers = ["nvidia"];
    };
  };

  nixpkgs = {
    config = {
      cudaCapabilities = ["6.1"];
    };
    overlays = [
      (final: _: {
        cudaPackages = final.cudaPackages_12;
      })
    ];
  };

  hardware = {
    nvidia = {
      nvidiaSettings = false;

      open = false;

      branch = "legacy_580";
    };
  };
}
