{ inputs, pkgs, ... }:
{
  microvm.vms.vm-jellyswarrm = {
    extraModules = [
      ./common.nix
      inputs.jellyswarrm.nixosModules.default
    ];
    config = {
      microvm = {
        vcpu = 4;
        mem = 6144;
        vsock.cid = 5;
        interfaces = [
          {
            type = "tap";
            id = "vm-jellyswarrm";
            mac = "02:00:00:00:20:03";
          }
        ];
        credentialFiles.JELLYSWARRM_PASSWORD = "/run/secrets/jellyswarrm";
      };

      systemd.network.networks."20-lan".address = [ "192.168.20.52/23" ];

      services.jellyswarrm = {
        enable = true;
        host = "127.0.0.1";
        passwordFile = "/run/credentials/@system/JELLYSWARRM_PASSWORD";
        package = inputs.jellyswarrm.packages.x86_64-linux.jellyswarrm.overrideAttrs (old: {
          buildInputs = old.buildInputs ++ [ pkgs.zstd ];
          checkFlags = (old.checkFlags or [ ]) ++ [
            "--skip=item_store::records::tests::freed_slots_are_reused_and_hash_chains_survive_removal"
            "--skip=http_tests::pipeline::successful_mutations_refresh_cached_user_data_and_feeds_poll_when_due"
          ];
          preBuild = old.preBuild + ''
            sed -i 's/^UI_VERSION=.*/UI_VERSION=12.0.0/' crates/jellyswarrm-proxy/static/ui-version.env
          '';
        });
      };
    };
  };
}
