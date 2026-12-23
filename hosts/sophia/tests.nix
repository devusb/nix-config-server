(
  { lib, ... }:
  {
    name = "sophia";

    nodes = {
      sophia =
        { inputs, ... }:
        {
          imports = [
            ./default.nix
            inputs.nix-packages.nixosModules.default
            inputs.sops-nix.nixosModules.sops
          ];
          virtualisation = {
            memorySize = 8192;
            cores = 4;
            interfaces.enp1s0.vlan = 0;
            qemu.networkingOptions = lib.mkForce [
              "-net nic,netdev=user.0,model=virtio"
              "-netdev user,id=user.0,net=80.100.100.0/24,hostfwd=udp:127.0.0.1:50000-:50000"
            ];
          };
          systemd.network.links."11-wan-virt" = {
            matchConfig.OriginalName = "eth0";
            linkConfig.Name = "wan0";
          };
          services.alloy.enable = lib.mkForce false;
        };

      lanClient =
        { pkgs, ... }:
        {
          environment.systemPackages = [ pkgs.libnatpmp ];
          virtualisation.vlans = [ 0 ];
          networking = {
            useNetworkd = true;
            useDHCP = false;
            firewall.enable = false;
            interfaces.lan.useDHCP = true;
            vlans = {
              lan = {
                id = 10;
                interface = "eth1";
              };
            };
          };
        };

      serverClient =
        { pkgs, ... }:
        {
          environment.systemPackages = with pkgs; [
            libnatpmp
            socat
          ];
          virtualisation.vlans = [ 0 ];
          networking = {
            useNetworkd = true;
            useDHCP = false;
            firewall.enable = false;
            interfaces.server = {
              useDHCP = true;
              macAddress = "9c:6b:00:22:1d:20";
            };
            vlans = {
              server = {
                id = 20;
                interface = "eth1";
              };
            };
          };
        };

    };

    testScript =
      { ... }:
      ''
        import socket
        import time

        start_all()
        sophia.wait_for_unit("kea-dhcp4-server.service")

        lanClient.systemctl("start systemd-networkd-wait-online.service")
        lanClient.wait_for_unit("systemd-networkd-wait-online.service")
        lanClient.succeed("ip add | grep 192.168.10.51")

        serverClient.systemctl("start systemd-networkd-wait-online.service")
        serverClient.wait_for_unit("systemd-networkd-wait-online.service")
        serverClient.succeed("ip add | grep 192.168.20.109")

        lanClient.wait_until_succeeds("ping -c 5 192.168.10.1")
        lanClient.wait_until_succeeds("ping -c 5 192.168.20.109")
        serverClient.wait_until_succeeds("ping -c 5 192.168.20.1")
        serverClient.wait_until_succeeds("ping -c 5 192.168.10.51")

        with subtest("NAT-PMP maps the tailscale port for server hosts"):
            sophia.wait_for_unit("miniupnpd.service")
            serverClient.succeed("natpmpc -g 192.168.20.1 -a 50000 41641 udp 300 | grep 'Mapped public port 50000'")
            serverClient.succeed("systemd-run --unit=listener socat -u UDP-RECV:41641 CREATE:/tmp/received")
            serverClient.wait_until_succeeds("ss -lun | grep 41641")
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as wan:
                for _ in range(5):
                    wan.sendto(b"from-wan", ("127.0.0.1", 50000))
                    time.sleep(1)
            serverClient.succeed("grep from-wan /tmp/received")
            serverClient.succeed("natpmpc -g 192.168.20.1 -a 50000 41641 udp 0")
            serverClient.succeed("natpmpc -g 192.168.20.1 -a 0 41641 udp 300 | grep -E 'Mapped public port (49|5[0-9]|6[0-5])[0-9]{3} '")

        with subtest("NAT-PMP refuses other ports and hosts"):
            for args in ["50001 22 tcp", "50001 22 udp"]:
                output = serverClient.fail(f"natpmpc -g 192.168.20.1 -a {args} 300 2>&1")
                assert "not authorized" in output.lower(), output
            for gateway in ["192.168.10.1", "192.168.20.1"]:
                output = lanClient.fail(f"natpmpc -g {gateway} -a 50002 41641 udp 300 2>&1")
                assert "not authorized" in output.lower(), output

        with subtest("NAT-PMP maps the tailscale port for tomservo"):
            lanClient.succeed("ip addr add 192.168.10.110/23 dev lan")
            lanClient.succeed("ip route add 192.168.10.1/32 dev lan src 192.168.10.110")
            lanClient.succeed("natpmpc -g 192.168.10.1 -a 50002 41641 udp 300 | grep 'Mapped public port 50002'")
            output = lanClient.fail("natpmpc -g 192.168.10.1 -a 50003 22 tcp 300 2>&1")
            assert "not authorized" in output.lower(), output
      '';

  }
)
