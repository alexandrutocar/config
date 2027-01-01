{pkgs, ...}: {
  boot.kernelPackages = pkgs.linuxPackages_7_3;

  security = {
    forcePageTableIsolation = true;

    protectKernelImage = true;
  };
}
