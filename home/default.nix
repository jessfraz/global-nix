{
  pkgs,
  lib,
  inputs,
  homeDir,
  username,
  ...
}: let
  ghosttyPkg =
    if pkgs.stdenv.hostPlatform.isLinux
    then inputs.ghostty.packages.${pkgs.stdenv.hostPlatform.system}.default
    else null;
  kittycadPrAutomerge = pkgs.writeShellApplication {
    name = "kittycad-pr-automerge";
    runtimeInputs = with pkgs; [
      bash
      coreutils
      gh
      gnugrep
      gnused
      jq
    ];
    text = builtins.readFile ../scripts/kittycad-pr-automerge;
  };
in {
  imports = [
    ./programs/bash.nix
    ./programs/codex-daemon.nix
    ./programs/credentials.nix
    ./programs/git.nix
    ./programs/gpg.nix
    ./programs/starship.nix
  ];

  home = {
    username = username;
    homeDirectory = lib.mkForce homeDir;

    # Activation resets PATH; the config renderer needs Switchboard to validate.
    extraActivationPath = [
      inputs.switchboard.packages.${pkgs.stdenv.hostPlatform.system}.switchboard
    ];

    # This value determines the Home Manager release that your configuration is
    # compatible with. This helps avoid breakage when a new Home Manager release
    # introduces backwards incompatible changes.
    #
    # You should not change this value, even if you update Home Manager. If you do
    # want to update the value, then make sure to first check the Home Manager
    # release notes.
    stateVersion = "25.05"; # Please read the comment before changing.
  };

  programs = {
    home-manager = {
      # Let Home Manager install and manage itself.
      enable = true;
    };

    man = {
      enable = true;
    };

    ssh = {
      enable = true;
      # Home Manager is deprecating implicit defaults; be explicit.
      enableDefaultConfig = false;
      extraConfig = ''
        # Ensure gpg-agent's TTY is updated before SSH auth prompts.
        Match host * exec "gpg-connect-agent updatestartuptty /bye"
      '';
      settings = {
        "github.com" = {
          KexAlgorithms = "mlkem768x25519-sha256";
        };
        "*" = {
          AddKeysToAgent = "yes";
        };
      };
    };

    ghostty = {
      enable = pkgs.stdenv.hostPlatform.isLinux;

      package = ghosttyPkg;

      settings = {
        command = "/etc/profiles/per-user/${username}/bin/bash";
        font-family = "Hack Nerd Font Mono";
        theme = "Ayu Mirage";
        macos-titlebar-style = "tabs";
        background-opacity = 0.9;
        background-blur-radius = 20;
        window-width = 180;
        window-height = 50;
        shell-integration-features = "no-title,cursor,sudo,ssh-env,ssh-terminfo";
      };

      enableBashIntegration = true;
    };
  };

  home.packages = [
    kittycadPrAutomerge
  ];

  fonts.fontconfig.enable = true;
}
