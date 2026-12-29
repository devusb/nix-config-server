{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:
let
  domain = "spdr.devusb.us";
  caddyHelpers = import ../../lib/caddy-helpers.nix { inherit domain; };
in
{
  imports = [
    ../common
    ./hardware-configuration.nix
    inputs.nixos-hardware.nixosModules.apple-t2
  ];

  deployment = {
    targetHost = "spdr";
    targetPort = 22;
    targetUser = "mhelton";
  };

  boot.loader = {
    efi.efiSysMountPoint = "/boot";
    systemd-boot.enable = true;
  };
  boot.loader.timeout = 10;

  # zfs
  boot.supportedFilesystems = [ "zfs" ];
  boot.kernelParams = [ "zfs.zfs_arc_max=2147483648" ];
  networking.hostId = "9141a4f1";

  services.zfs.autoScrub = {
    enable = true;
    interval = "*-*-01,15 00:00:00";
  };
  services.zfs.trim.enable = true;

  fileSystems."/var/lib/plex" = {
    device = "media/plex";
    fsType = "zfs";
    options = [ "nofail" ];
  };
  fileSystems."/var/lib/jellyfin" = {
    device = "media/jellyfin";
    fsType = "zfs";
    options = [ "nofail" ];
  };

  # erase your darlings
  boot.initrd.systemd.services.rollback = {
    description = "Rollback root filesystem to a pristine state on boot";
    wantedBy = [ "initrd.target" ];
    after = [ "zfs-import-rpool.service" ];
    before = [ "sysroot.mount" ];
    path = [ pkgs.zfs ];
    unitConfig.DefaultDependencies = "no";
    serviceConfig.Type = "oneshot";
    script = ''
      zfs rollback -r rpool/local/root@blank
    '';
  };
  environment.persistence."/persist" = {
    hideMounts = true;
    directories = [
      "/etc/nixos"
      "/var/lib/tailscale"
      "/var/lib/acme"
      "/var/lib/zz-sdjson"
      "/var/log"
      "/etc/NetworkManager/system-connections"
      "/var/lib/systemd/coredump"
      "/var/lib/nixos"
    ];
    files = [
      "/etc/machine-id"
      "/etc/ssh/ssh_host_ed25519_key"
      "/etc/ssh/ssh_host_ed25519_key.pub"
      "/etc/ssh/ssh_host_rsa_key"
      "/etc/ssh/ssh_host_rsa_key.pub"
    ];
    users.mhelton = {
      directories = [
        {
          directory = ".ssh";
          mode = "0700";
        }
      ];
      files = [
        ".bash_history"
      ];
    };
  };

  sops.age.sshKeyPaths = map (x: "/persist" + x.path) config.services.openssh.hostKeys;

  sops.secrets.mhelton_password = {
    neededForUsers = true;
  };
  users = {
    mutableUsers = false;
    users.mhelton.hashedPasswordFile = config.sops.secrets.mhelton_password.path;
  };

  # networking
  networking.hostName = "spdr";
  networking.networkmanager.enable = true;
  boot.kernel.sysctl."net.ipv6.conf.all.forwarding" = 1;
  boot.kernel.sysctl."net.ipv4.ip_forward" = 1;
  networking.firewall.trustedInterfaces = [ "tailscale0" ];

  system.stateVersion = "23.05";

  time.timeZone = "US/Eastern";

  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver
      intel-compute-runtime-legacy1
    ];
  };
  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "iHD";
  };

  # tailscale
  sops.secrets.ts_key = {
    sopsFile = ../../secrets/tailscale.yaml;
  };
  services.tailscale-autoconnect = {
    enable = true;
    extraTailscaleArgs = [
      "--advertise-exit-node"
      "--accept-routes"
      "--operator=caddy"
    ];
    authKeyFile = config.sops.secrets.ts_key.path;
  };

  services.openssh = {
    hostKeys = [
      {
        path = "/etc/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
      {
        path = "/etc/ssh/ssh_host_rsa_key";
        type = "rsa";
        bits = 4096;
      }
    ];
  };

  environment.systemPackages = with pkgs; [
    libva-utils
  ];

  sops.secrets.cloudflare = { };
  security.acme = {
    acceptTerms = true;
    defaults.email = "devusb@devusb.us";
    certs = {
      "${domain}" = {
        domain = "*.${domain}";
        dnsProvider = "cloudflare";
        environmentFile = config.sops.secrets.cloudflare.path;
        extraLegoFlags = [ "--dns.propagation.disable-rns" ];
      };
    };
  };

  services.plex = {
    enable = true;
    dataDir = "/var/lib/plex";
    openFirewall = true;
    package = pkgs.plexpass;
  };
  systemd.services.plex.unitConfig.RequiresMountsFor = [ "/var/lib/plex" ];

  services.jellyfin = {
    enable = true;
    cacheDir = "/var/lib/jellyfin/cache";
  };
  systemd.services.jellyfin.unitConfig.RequiresMountsFor = [ "/var/lib/jellyfin" ];
  systemd.services.jellyfin.serviceConfig = {
    ProtectSystem = lib.mkForce "strict";
    ReadWritePaths = [
      "/var/lib/jellyfin"
    ];

    TemporaryFileSystem = [ "/var/lib:ro" ];
    BindReadOnlyPaths = [ "/var/lib/zz-sdjson" ];
    BindPaths = [ "/var/lib/jellyfin" ];
    InaccessiblePaths = [ "/run/secrets.d" ];

    ProtectHome = true;

    IPAddressAllow = [
      "192.168.1.148"
      "192.168.1.81"
    ];
    IPAddressDeny = [
      "10.0.0.0/8"
      "172.16.0.0/12"
      "192.168.0.0/16"
      "169.254.0.0/16"
      "100.64.0.0/10"
      "fc00::/7"
      "fe80::/10"
    ];
  };
  sops.secrets.zz-sdjson.owner = "zz-sdjson";
  services.zz-sdjson = {
    enable = true;
    configFile = config.sops.secrets.zz-sdjson.path;
  };

  services.caddy = {
    enable = true;
    virtualHosts = with caddyHelpers; {
      "jellyfin.${domain}" = helpers.mkVirtualHost 8096;
      "plex.${domain}" = helpers.mkVirtualHost 32400;
    };
  };

}
