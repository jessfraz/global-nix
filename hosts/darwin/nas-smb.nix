{
  config,
  lib,
  pkgs,
  hostname,
  homeDir,
  username,
  ...
}: let
  userConfig = config.home-manager.users.${username};
  settingsProfile = "/nix/var/nix/profiles/nas-smb-settings";
  mountPackage =
    lib.findFirst (package: package.name == "nas-smb-mount")
    (throw "NAS SMB mount package is missing")
    userConfig.home.packages;
  mountWithSettings = pkgs.writeShellScript "nas-smb-with-settings" ''
    settings=${lib.escapeShellArg settingsProfile}
    if [[ ! -f "$settings" || ! ${lib.escapeShellArg "${homeDir}/Library/Preferences/nsmb.conf"} -ef "$settings" ]]; then
      echo "NAS SMB client settings are missing; leaving the mount unchanged." >&2
      exit 1
    fi
    exec ${lib.getExe mountPackage} "$@"
  '';
in {
  home-manager.users.${username}.home.file."Library/Preferences/nsmb.conf".source =
    userConfig.lib.file.mkOutOfStoreSymlink settingsProfile;

  launchd.user.agents."${hostname}.nas-smb" = {
    serviceConfig = {
      ProgramArguments = [
        (toString mountWithSettings)
        "--mount-point"
        "${homeDir}/NAS/Shared_Drive"
      ];
      RunAtLoad = true;
      StartInterval = 300;
      ProcessType = "Background";
      StandardOutPath = "${homeDir}/Library/Logs/nas-smb.log";
      StandardErrorPath = "${homeDir}/Library/Logs/nas-smb.log";
      Umask = 63;
    };
  };
}
