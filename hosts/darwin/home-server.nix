{
  lib,
  pkgs,
  ...
}: let
  timeConfig = "/nix/var/nix/profiles/ntp-settings";
in {
  services.agent.role = "coordinator";

  # Keep the listening address and permitted clients in a private Nix profile.
  # macOS timed continues to own the system clock.
  launchd.daemons.chronyd.serviceConfig = {
    ProgramArguments = [
      "${pkgs.chrony}/bin/chronyd"
      "-n"
      "-4"
      "-x"
      "-u"
      "nobody"
      "-f"
      timeConfig
    ];
    KeepAlive.PathState."${timeConfig}" = true;
    ThrottleInterval = 30;
  };

  nixpkgs.overlays = lib.mkAfter [
    (final: prev: let
      unwrapped = prev._1password-cli;
      wrapper = final.writeScript "op" ''
        #!${final.python3}/bin/python3
        import os
        import sys

        # Service-account calls can block on macOS privacy prompts for the desktop app.
        if os.environ.get("OP_SERVICE_ACCOUNT_TOKEN"):
            os.environ["OP_LOAD_DESKTOP_APP_SETTINGS"] = "false"

        op = "${unwrapped}/bin/op"
        os.execv(op, [op, *sys.argv[1:]])
      '';
    in {
      _1password-cli = final.symlinkJoin {
        inherit (unwrapped) name version meta;
        paths = [unwrapped];
        postBuild = ''
          ln -sf ${wrapper} "$out/bin/op"
        '';
      };
    })
  ];

  imports = [
    ./tailscale-home-server.nix
    ./coredns.nix
    ./nas-smb.nix
    ./containers/tripitcalb0t.nix
    ./containers/znc.nix
  ];

  globalNix.determinateNix.extraConfig = ''
    max-jobs = 1
    cores = 2
  '';

  homebrew = {
    enable = true;

    brews = [
      "docker"
    ];

    casks = [
      "docker"
    ];
  };
}
