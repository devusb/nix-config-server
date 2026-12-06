{
  config,
  caddyHelpers,
  pkgs,
  ...
}:
{
  services.stump = {
    enable = true;
    environmentFile = config.sops.secrets.stump.path;
    environment = {
      STUMP_MAX_FILE_UPLOAD_SIZE = toString (100 * 1024 * 1024);
    };
  };

  environment.systemPackages = [ pkgs.stump ];

  services.caddy.virtualHosts = with caddyHelpers; {
    "stump.${domain}" = helpers.mkVirtualHost config.services.stump.port;
  };
}
