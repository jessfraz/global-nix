{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  codex = inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.codex;
  start = ["${codex}/bin/codex" "app-server" "daemon" "start"];
  path = "${config.home.profileDirectory}/bin:/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin";
in {
  # Codex starts or reuses its private daemon and owns its sessions and socket.
  launchd.agents.codex-daemon = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    config = {
      # Desktop and the phone must attach to the same running turns as workers.
      # Its native WebSocket client supports the private Unix socket directly.
      ProgramArguments = [
        (toString (pkgs.writeShellScript "start-codex-daemon" ''
          set -e
          ${lib.escapeShellArgs start}
          exec /bin/launchctl setenv CODEX_APP_SERVER_WS_URL \
            ${lib.escapeShellArg "ws+unix://localhost${config.home.homeDirectory}/.codex/app-server-control/app-server-control.sock:/rpc"}
        ''))
      ];
      RunAtLoad = true;
      EnvironmentVariables.PATH = path;
    };
  };

  systemd.user.services.codex-daemon = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    Unit.Description = "Start the shared local Codex app server";
    Service = {
      Type = "oneshot";
      ExecStart = lib.concatStringsSep " " start;
      Environment = ["PATH=${path}"];
      RemainAfterExit = true;
      # The starter can attach to an existing daemon. Relaunching the starter
      # must leave native chats running until Codex itself closes them.
      KillMode = "process";
    };
    Install.WantedBy = ["default.target"];
  };
}
