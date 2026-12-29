{pkgs}: let
  # Exercise reconciliation with a stale local mapping and no matching service
  # in the control plane. Keep all Serve state inside the build directory.
  tailscale = pkgs.writeShellScriptBin "tailscale" ''
    set -eu
    shift # --socket
    case "$*" in
      "status --json")
        ${pkgs.jq}/bin/jq -Rn '{
          BackendState:"Running",
          Self:{Tags:["tag:home-server"], CapMap:{"service-host":[inputs | {(.):[443]}]}}
        }' < advertised
        ;;
      "get --json"|"serve status --json") echo '{}' ;;
      "set "*) ;;
      "serve get-config --service="*)
        file="''${3#--service=}.json"
        if test -f "$file"; then cat "$file"; else echo '{}'; fi
        ;;
      "serve drain "*) touch "$3.drained" ;;
      "serve clear "*) test -f "$3.drained"; rm -f "$3.json" ;;
      "serve --service="*" --tls-terminated-tcp=443 "*)
        printf '{"version":"0.0.1","endpoints":{"tcp:443":"tls-terminated-tcp://%s"}}\n' \
          "''${4#tcp://}" > "''${2#--service=}.json"
        ;;
      "serve advertise svc:plex") echo "Retired service advertised" >&2; exit 1 ;;
      "serve advertise "*) echo "$3" >> advertised ;;
      *) echo "Unexpected tailscale command: $*" >&2; exit 1 ;;
    esac
  '';
  server = import ../hosts/darwin/tailscale-home-server.nix {
    inherit (pkgs) lib;
    pkgs = pkgs // {inherit tailscale;};
    hostname = "test";
  };
  reconcile = pkgs.writeShellScript "reconcile" server.launchd.daemons.tailscale-home-server.script;
in
  pkgs.runCommand "tailscale-home-server-daemon-check" {} ''
    echo '{"version":"0.0.1","endpoints":{"tcp:443":"tls-terminated-tcp://old.invalid:1234"}}' > svc:plex.json
    for run in 1 2; do
      : > advertised
      ${reconcile}
      test ! -e svc:plex.json
      grep -qx 'svc:irc' advertised
    done
    touch "$out"
  ''
