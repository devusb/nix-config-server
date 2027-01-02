{ ... }:
{
  imports = [
    ../../modules/tailscale-serve.nix
  ];
  networking.hostName = "attic";
  services.tailscale-serve = {
    enable = true;
    port = 8080;
    funnel = true;
    authKeyFile = "/run/secrets/ts_key";
  };
  services.tailscale.port = 0;

  services.atticd = {
    enable = true;
    environmentFile = "/run/secrets/attic_secret";
    settings = {
      storage = {
        type = "local";
        path = "/nix-cache";
      };
      chunking = {
        nar-size-threshold = 33554432;
        min-size = 4194304;
        avg-size = 16777216;
        max-size = 67108864;
      };
      database.url = "postgresql:///atticd?host=/run/postgresql&user=atticd";
      garbage-collection.interval = "14 days";
      garbage-collection.default-retention-period = "90 days";
    };
  };

  services.postgresql = {
    enable = true;
    ensureDatabases = [ "atticd" ];
    ensureUsers = [
      {
        name = "atticd";
        ensureDBOwnership = true;
      }
    ];
  };

  system.stateVersion = "24.05";
}
