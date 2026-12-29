{ inputs, config, ... }:
{
  imports = [ inputs.istock-check.nixosModules.default ];

  services.istock-check = {
    enable = true;
    environmentFile = config.sops.secrets.istock_check.path;
    metricsPort = 9101;
    addPrometheusScrapeConfig = true;
    settings = {
      parts = [
        "MDH14LL/A"
        "MDH24LL/A"
        "MDH34LL/A"
        "MDH44LL/A"
      ];
      zips = [
        "37923"
        "77523"
      ];
    };
  };
}
