{
  config,
  hostname,
  lib,
  pkgs,
  ...
}: let
  pinentryPkg =
    if pkgs.stdenv.hostPlatform.isLinux
    then pkgs.pinentry-tty
    else pkgs.pinentry_mac;
  macMini = hostname == "macmini";
  miniPassphrase = "op://6f2yinpr4l6tp3qctbinvb3cky/il5v3cln7l3oxusfcylos3kssq/GPG/passphrase";
  miniSigningKey = "8B326AEF32845C657EE96CC6DD6B3B46E05AE39D!";
  gitGpg = pkgs.writeShellApplication {
    name = "git-gpg";
    derivationArgs = {
      name = "hm_macmini-git-gpg";
      preferLocalBuild = true;
      allowSubstitutes = false;
    };
    text = ''
      # Git passes its exact signing key as an argument. Verification and other
      # keys use ordinary GnuPG without accessing the mini's credential.
      for arg in "$@"; do
        if [[ "$arg" == "${miniSigningKey}" ]]; then
          exec ${pkgs.gnupg}/bin/gpg --batch --pinentry-mode loopback --passphrase-fd 3 "$@" \
            3< <("${config.home.profileDirectory}/bin/with-credentials" op.personal -- op read "${miniPassphrase}" --no-newline)
        fi
      done
      exec ${pkgs.gnupg}/bin/gpg "$@"
    '';
  };
  gitSsh = pkgs.writeShellApplication {
    name = "ssh";
    # This host-specific wrapper is not a public cache package.
    derivationArgs = {
      name = "hm_macmini-git-ssh";
      preferLocalBuild = true;
      allowSubstitutes = false;
    };
    runtimeInputs = [pkgs.gnupg];
    text = ''
      if agent_socket="$(gpgconf --list-dirs agent-ssh-socket)" &&
        [[ -z "''${SSH_AUTH_SOCK:-}" || "$SSH_AUTH_SOCK" == "$agent_socket" ]]; then
        export SSH_AUTH_SOCK="$agent_socket"
        # Unlock only the Mac mini's existing software SSH key when its cache is cold.
        keygrip=1768DC64852935BC09D6C53D51BE019C3496FC65
        if key_info="$(gpg-connect-agent "KEYINFO $keygrip" /bye)" &&
          [[ "$key_info" == "S KEYINFO $keygrip D - - - P "* ]]; then
          reference=${miniPassphrase}
          if ! "${config.home.profileDirectory}/bin/with-credentials" op.personal -- op read "$reference" --no-newline |
            "${pkgs.gnupg}/libexec/gpg-preset-passphrase" --preset "$keygrip"; then
            printf '%s\n' 'Could not unlock the Mac mini SSH key from 1Password.' >&2
          fi
        fi
      fi
      exec ${pkgs.openssh}/bin/ssh "$@"
    '';
  };
in {
  programs.git = lib.mkIf macMini {
    signing = {
      key = miniSigningKey;
      format = "openpgp";
      signer = "${gitGpg}/bin/git-gpg";
    };
    settings.core.sshCommand = "${gitSsh}/bin/ssh";
  };

  programs.gpg = {
    enable = true;

    homedir = "${config.home.homeDirectory}/.gnupg";

    settings = {
      default-key = "0x18F3685C0022BFF3";
      # Disable inclusion of the version string in ASCII armored output
      no-emit-version = true;
      # Disable comment string in clear text signatures and ASCII armored messages
      no-comments = true;
      # Display long key IDs
      keyid-format = "0xlong";
      # List all keys (or the specified ones) along with their fingerprints
      with-fingerprint = true;
      # Display the calculated validity of user IDs during key listings
      list-options = "show-uid-validity";
      verify-options = "show-uid-validity";

      # Try to use the GnuPG-Agent. With this option, GnuPG first tries to connect to
      # the agent before it asks for a passphrase.
      use-agent = true;

      charset = "utf-8";
      fixed-list-mode = true;

      personal-cipher-preferences = "AES256 AES192 AES CAST5";
      # list of personal digest preferences. When multiple ciphers are supported by
      # all recipients, choose the strongest one
      personal-digest-preferences = "SHA512 SHA384 SHA256 SHA224";
      # message digest algorithm used when signing a key
      cert-digest-algo = "SHA512";
      s2k-cipher-algo = "AES256";
      s2k-digest-algo = "SHA512";
      # This preference list is used for new keys and becomes the default for
      # "setpref" in the edit menu
      default-preference-list = "SHA512 SHA384 SHA256 SHA224 AES256 AES192 AES CAST5 ZLIB BZIP2 ZIP Uncompressed";
    };

    scdaemonSettings = {
      disable-ccid = true;
    };
  };

  services.gpg-agent = {
    enable = true;
    enableSshSupport = true;
    extraConfig = lib.mkIf macMini "allow-preset-passphrase";
    pinentry = {
      package = pinentryPkg;
    };

    # One day for both idle expiry and maximum lifetime.
    defaultCacheTtl = 86400;
    maxCacheTtl = 86400;
    defaultCacheTtlSsh = 86400;
    maxCacheTtlSsh = 86400;

    enableBashIntegration = true;

    verbose = true;
  };
}
