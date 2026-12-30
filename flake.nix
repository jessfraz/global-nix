{
  description = "Desktop and laptop configuration for NixOS and macOS";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # rust toolchains, see https://github.com/oxalica/rust-overlay
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ghostty = {
      url = "github:ghostty-org/ghostty";
    };

    rex = {
      # Pin the public release artifact so builds need no alpha package token.
      url = "https://dl.superlogical.com/public/pkgs/rex/nix/preview/1.0.0-preview.2.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disktree = {
      url = "github:tobi/disktree";
      flake = false;
    };

    dotfiles = {
      url = "github:jessfraz/dotfiles/3448144f3338aa7b82c542ea1878bfca862b7dba";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # Refresh KCL independently of dotvim's checked-in lockfile.
    modeling-app = {
      url = "github:kittycad/modeling-app";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    dotvim = {
      url = "git+https://github.com/jessfraz/.vim";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.rust-overlay.follows = "rust-overlay";
      inputs.modeling-app.follows = "modeling-app";
    };

    zoo-cli = {
      url = "github:kittycad/cli";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    codex = {
      url = "github:openai/codex/rust-v0.180.0";
      flake = false;
    };

    switchboard = {
      url = "github:jessfraz/switchboard/da4175cc2db8cf9ce262816941341ff5ba71b0ff";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    ha-shop = {
      url = "github:KittyCAD/ha-shop/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    haas-stats = {
      url = "github:KittyCAD/haas-stats/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    ha-packages = {
      url = "github:jessfraz/ha-packages/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    ha-downloads = {
      url = "github:jessfraz/ha-downloads/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    ha-maintenance = {
      url = "github:jessfraz/ha-maintenance/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    ha-filevault = {
      url = "github:jessfraz/ha-filevault/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    ha-closet = {
      url = "github:jessfraz/ha-closet/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    ha-utilities = {
      url = "github:jessfraz/ha-utilities/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    ha-mail = {
      url = "github:jessfraz/ha-mail/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    ha-property = {
      url = "github:jessfraz/ha-property/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    beep-boop.url = "github:jessfraz/beep-boop";

    # FlakeHub CLI (fh)
    fh = {
      url = "https://flakehub.com/f/DeterminateSystems/fh/*.tar.gz";
    };
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
    nix-darwin,
    rust-overlay,
    ghostty,
    rex,
    disktree,
    dotfiles,
    modeling-app,
    dotvim,
    zoo-cli,
    codex,
    switchboard,
    ha-shop,
    haas-stats,
    ha-packages,
    ha-downloads,
    ha-maintenance,
    ha-filevault,
    ha-closet,
    ha-utilities,
    ha-mail,
    ha-property,
    beep-boop,
    fh,
  } @ inputs: let
    withNativeLibraries = libraries: package:
      package.overrideAttrs (old: {
        buildInputs = (old.buildInputs or []) ++ libraries;
      });

    # Keep the editor bundle and Home Manager modules on the same repaired KCL.
    dotvimWithAwsLc = let
      upstreamOutputs = (import "${dotvim}/flake.nix").outputs (dotvim.inputs
        // {
          self = dotvimWithAwsLc;
        });
    in
      dotvim
      // upstreamOutputs
      // {
        packages =
          nixpkgs.lib.mapAttrs (system: packages: let
            pkgs = nixpkgs.legacyPackages.${system};
          in
            packages
            // {
              kcl-language-server = packages.kcl-language-server.overrideAttrs (old: {
                buildInputs = pkgs.lib.remove pkgs.openssl (old.buildInputs or []) ++ [pkgs.aws-lc];
              });
            })
          upstreamOutputs.packages;
      };

    # Global variables
    username = "jessfraz";
    githubUsername = username; # This is the case for me but might not be for everyone.
    gitGpgKey = "18F3685C0022BFF3";
    gitName = "Jessie Frazelle";
    gitEmail = "github@jessfraz.com";

    # tpl variables
    tplIpPrefix = "10.42.9";
    tplResolverFile = "resolver/tpl"; # serves *.tpl

    overlay = final: prev: {
      _1password-cli =
        if prev.lib.versionAtLeast prev._1password-cli.version "2.43.0" || !(builtins.elem prev.stdenv.hostPlatform.system supportedSystems)
        then prev._1password-cli
        else
          prev._1password-cli.overrideAttrs (attrs: _: let
            dist = "https://cache.agilebits.com/dist/1P/op2/pkg/v${attrs.version}";
          in {
            version = "2.43.0";
            src =
              if prev.stdenv.hostPlatform.isDarwin
              then
                prev.fetchurl {
                  url = "${dist}/op_apple_universal_v${attrs.version}.pkg";
                  hash = "sha256-kXLAKVtulA6cmXMtheNGD8nOtCDzHLO+d6osMzVty04=";
                }
              else
                prev.fetchzip {
                  url = "${dist}/op_linux_amd64_v${attrs.version}.zip";
                  hash = "sha256-FZMuZKEAhcE/3bY1xhvi8isl/FtRvccihJek9XdjbYs=";
                  stripRoot = false;
                };
          });
      # Backport nixpkgs#596873 until the locked package has hybrid WireGuard.
      tailscale =
        if prev.lib.versionAtLeast prev.tailscale.version "1.106.3"
        then prev.tailscale
        else
          prev.tailscale.overrideAttrs (attrs: _: {
            version = "1.106.3";
            src = prev.fetchFromGitHub {
              owner = "tailscale";
              repo = "tailscale";
              tag = "v${attrs.version}";
              hash = "sha256-xdNOzdp+ZI4y2zL4nYnvccFxq/cchQ+S3AG3Qwyf2/w=";
            };
            # Both patches in the locked derivation are included in this release.
            patches = [];
            vendorHash = "sha256-OtxkMh/cpH2wN0+yThIRCVgtTwzK7rCqDl0LDgrVEYg=";
          });
      # Keep the cache/ACL regression enabled without requiring host loopback aliases.
      coredns = prev.coredns.overrideAttrs (old: {
        patches =
          (old.patches or [])
          ++ [
            ./pkgs/coredns-cache-acl-test.patch
            # Stabilize network tests on Darwin without skipping their assertions.
            ./pkgs/coredns-test-timeouts.patch
          ];
        postPatch =
          (old.postPatch or "")
          + prev.lib.optionalString prev.stdenv.hostPlatform.isDarwin ''
            # This source-address test needs an extra loopback alias on Darwin.
            substituteInPlace plugin/pkg/proxy/doq_test.go \
              --replace-fail \
                "func TestProxyDoQSourceAddress(" \
                "func SkipProxyDoQSourceAddress("
          '';
      });
      axiomCli = prev.callPackage ./pkgs/axiom-cli.nix {};
      mole = prev.callPackage ./pkgs/mole.nix {};
      rampCli = prev.callPackage ./pkgs/ramp-cli.nix {};
      slackCli = prev.callPackage ./pkgs/slack-cli.nix {};
    };

    commonOverlays = [
      overlay
      rust-overlay.overlays.default
    ];

    codexCargoToml = builtins.fromTOML (builtins.readFile "${codex}/codex-rs/Cargo.toml");
    codexVersion = codexCargoToml.workspace.package.version;

    # Define the systems we want to support
    supportedSystems = ["aarch64-darwin" "x86_64-linux"];

    # Helper function to generate attributes for each system
    forAllSystems = f:
      builtins.listToAttrs (map (system: {
          name = system;
          value = f system;
        })
        supportedSystems);

    # Create packages for each system
    mkPackages = system: let
      # Apply allowUnfree to all package sets
      pkgs = import nixpkgs {
        inherit system;
        config = {
          allowUnfree = true;
        };
        overlays = commonOverlays;
      };
      rustBin = pkgs.rust-bin.stable.latest;
      rustToolchain = rustBin.minimal.override {
        extensions = [
          "rust-src"
          "clippy"
          "rustfmt"
        ];
      };
      # Zoo uses rustls with system AWS-LC, not the OpenSSL library.
      zooCli = zoo-cli.packages.${pkgs.stdenv.hostPlatform.system}.zoo.overrideAttrs (final: old:
        {
          buildInputs = pkgs.lib.remove pkgs.openssl (old.buildInputs or []) ++ [pkgs.aws-lc];
        }
        // pkgs.lib.optionalAttrs (zoo-cli.rev == "251cfca75d4f03c213e95da2f81a8d497a62755f") {
          # This upstream revision has a stale Cargo vendor hash.
          cargoHash = "sha256-cH4P/t5jySHEe0QEqGiwtn5Nqw5ESbm3VQZcgo8nPyw=";
          cargoDeps = old.cargoDeps.overrideAttrs (deps: {
            vendorStaging = deps.vendorStaging.overrideAttrs (_: {
              outputHash = final.cargoHash;
            });
          });
        });
      beepBoopCli = beep-boop.packages.${system}.beep-boop;
      chromeControl = pkgs.callPackage ./pkgs/chrome-control.nix {};
      cliCompletions = pkgs.callPackage ./pkgs/cli-completions.nix {inherit zooCli;};
      stripeCli = pkgs."stripe-cli";
      rustPlatform = pkgs.makeRustPlatform {
        cargo = rustBin.minimal;
        rustc = rustBin.minimal;
      };
      disktreePackage = pkgs.callPackage ./pkgs/disktree.nix {
        src = disktree;
        inherit rustPlatform;
      };
      codexCli = pkgs.callPackage ./pkgs/codex.nix {
        version = codexVersion;
        upstreamSource = codex;
      };
      switchboardPackages = switchboard.packages.${pkgs.stdenv.hostPlatform.system};
      switchboardClis = [
        switchboardPackages.switchboard
        switchboardPackages.mychart
        switchboardPackages.mindbody
        switchboardPackages.messages
        switchboardPackages.momence
        switchboardPackages.phone
        switchboardPackages.plaid
        switchboardPackages.schwab
      ];
      shopCli = ha-shop.packages.${system}.ha-shop;
      haasCli = haas-stats.packages.${system}.haas-stats;
      packagesCli = withNativeLibraries [pkgs.aws-lc pkgs.sqlite] ha-packages.packages.${system}.ha-packages;
      maintenanceCli = withNativeLibraries [pkgs.aws-lc pkgs.sqlite] ha-maintenance.packages.${system}.ha-maintenance;
      filevaultCli = withNativeLibraries [pkgs.aws-lc pkgs.sqlite] ha-filevault.packages.${system}.ha-filevault;
      downloadsCli = withNativeLibraries [pkgs.aws-lc] ha-downloads.packages.${system}.ha-downloads;
      closetCli = withNativeLibraries [pkgs.aws-lc pkgs.sqlite] ha-closet.packages.${system}.ha-closet;
      utilitiesCli = withNativeLibraries [pkgs.aws-lc pkgs.sqlite] (
        ha-utilities.packages.${system}.ha-utilities.overrideAttrs (_:
          pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
            # Keep SQLite-heavy fixture checks inside their existing wait bounds.
            dontUseCargoParallelTests = true;
          })
      );
      mailCli = withNativeLibraries [pkgs.aws-lc pkgs.sqlite] ha-mail.packages.${system}.ha-mail;
      propertyCli = withNativeLibraries [pkgs.aws-lc pkgs.sqlite] ha-property.packages.${system}.ha-property;
      haClis = [shopCli haasCli packagesCli maintenanceCli filevaultCli downloadsCli closetCli utilitiesCli mailCli propertyCli];
      flakehubCli = fh.packages.${pkgs.stdenv.hostPlatform.system}.default;
      gwsPackage = pkgs.gws.overrideAttrs (old: {
        patches = (old.patches or []) ++ [./pkgs/gws-header-case.patch];
      });
      gwsCli = pkgs.symlinkJoin {
        name = "gws-file-credentials-${gwsPackage.version}";
        paths = [gwsPackage];
        nativeBuildInputs = [pkgs.makeWrapper];
        postBuild = ''
          wrapProgram "$out/bin/gws" --set GOOGLE_WORKSPACE_CLI_KEYRING_BACKEND file
        '';
        meta = gwsPackage.meta;
      };
      kicadPackage =
        if pkgs.stdenv.hostPlatform.isDarwin
        then pkgs.callPackage ./pkgs/kicad-bin.nix {}
        else pkgs.kicad;
      orcaSlicerPackage =
        if pkgs.stdenv.hostPlatform.isDarwin
        then pkgs.callPackage ./pkgs/orca-slicer-bin.nix {}
        else pkgs.orca-slicer;
      freecadPackage =
        if pkgs.stdenv.hostPlatform.isDarwin
        then pkgs.callPackage ./pkgs/freecad-bin.nix {}
        else pkgs.freecad;

      # Common packages for all systems
      commonPackages =
        (with pkgs; [
          _1password-cli
          beepBoopCli
          axiomCli
          awscli2
          bash
          bash-completion
          claude-code
          cliCompletions
          codexCli
          coreutils
          curl
          flakehubCli
          # Provide python with the 'rich' library for nicer stderr rendering
          # in scripts/prepare-commit-msg.py.
          (python312.withPackages (ps: [ps.rich]))
          rustToolchain
          findutils
          git
          git-lfs
          gwsCli
          gnumake
          gnupg
          gnused
          jq
          just
          lsof
          ncurses
          nodejs_22
          pinentry-tty
          rampCli
          ripgrep
          slackCli
          starship
          stripeCli
        ])
        ++ switchboardClis
        ++ haClis
        ++ (with pkgs; [
          tailscale
          tree
          uv
          vault
          watch
          yarn
          yubikey-manager
          zooCli
        ]);

      # System-specific packages
      systemSpecificPackages =
        if pkgs.stdenv.hostPlatform.isLinux
        then
          # Linux-specific packages
          with pkgs; [
            _1password-gui
            google-chrome
            pinentry-tty
            xclip
          ]
        else
          # macOS-specific packages
          with pkgs; [
            # Add macOS-specific packages here
            chromeControl
            mole
            pinentry_mac
          ];
      packageBundle = pkgs.buildEnv {
        name = "home-packages";
        paths = commonPackages ++ systemSpecificPackages;
      };
      cacheFarm = name: packages:
        pkgs.linkFarm name (map (package: {
            name = builtins.unsafeDiscardStringContext (builtins.baseNameOf package.outPath);
            path = package;
          })
          packages);
      # Publish these as soon as they're ready, before the rest of ci-cache.
      cliCache = cacheFarm "ci-cli-cache" (haClis ++ [zooCli]);
      # Public package roots are explicit and independent of host configuration.
      cachePackages =
        [
          cliCache
          packageBundle
          dotvimWithAwsLc.packages.${system}.editor-tools
          disktreePackage
          kicadPackage
          # Packages introduced by host and Home Manager modules, outside the
          # shared bundle. Keep this list independent of generated host configs.
          pkgs.bashInteractive
          pkgs.diffutils
          pkgs.fontconfig
          pkgs.irssi
          pkgs.jujutsu
          pkgs.man-db
          pkgs.nerd-fonts.hack
          pkgs.openssh
          pkgs.rsync
          # Providers are shared packages; no user's editor configuration.
          (pkgs.wrapNeovim pkgs.neovim-unwrapped {
            withPython3 = true;
            withRuby = true;
          })
        ]
        ++ commonPackages
        ++ systemSpecificPackages
        ++ dotvimWithAwsLc.packages.${system}.editor-tools.paths
        ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
          ghostty.packages.${system}.default
        ]
        ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
          (pkgs.callPackage ./pkgs/auto-dnd.nix {})
          pkgs.chrony
          pkgs.coredns
          pkgs.mas
          pkgs.socat
          pkgs.wireshark
          pkgs.zsh
          pkgs.nix-zsh-completions
          pkgs.texinfoInteractive
          orcaSlicerPackage
          freecadPackage
          pkgs.libredwg
        ];
      # Hosts install man/info outputs as well as executables. Use output paths
      # as link names so multi-output packages cannot overwrite each other.
      cacheOutputs =
        pkgs.lib.concatMap (package:
          map (output: pkgs.lib.getOutput output package) (pkgs.lib.unique (
            [(package.outputName or "out")]
            ++ (package.meta.outputsToInstall or [])
            ++ builtins.filter (output: builtins.hasAttr output package) ["man" "info"]
          )))
        cachePackages;
    in
      {
        ha-shop = shopCli;
        haas-stats = haasCli;
        ha-packages = packagesCli;
        ha-maintenance = maintenanceCli;
        ha-filevault = filevaultCli;
        ha-downloads = downloadsCli;
        ha-closet = closetCli;
        ha-utilities = utilitiesCli;
        ha-mail = mailCli;
        ha-property = propertyCli;
        beep-boop = beepBoopCli;
        zoo = zooCli;
        codex = codexCli;
        switchboard = switchboardPackages.switchboard;
        phone = switchboardPackages.phone;
        gws = gwsCli;
        cli-completions = cliCompletions;
        disktree = disktreePackage;
        kicad = kicadPackage;
        orca-slicer = orcaSlicerPackage;
        freecad = freecadPackage;
        libredwg = pkgs.libredwg;
        default = packageBundle;
        # Only package outputs belong in the public cache, never generated host
        # configurations or Home Manager generations.
        ci-cli-cache = cliCache;
        ci-cache = cacheFarm "ci-cache" cacheOutputs;
      }
      // pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
        chrome-control = chromeControl;
      };
  in {
    # Generate packages for all supported systems
    packages = forAllSystems mkPackages;

    devShells = forAllSystems (system: let
      pkgs = nixpkgs.legacyPackages.${system};
    in {
      default = pkgs.mkShell {
        packages = with pkgs; [python3 ruff just alejandra git];
      };
    });

    lib.cleanupBuildCachePolicy = "${dotfiles}/bin/build_cache_policy.py";

    checks.aarch64-darwin.package-selection = nixpkgs.legacyPackages.aarch64-darwin.callPackage ./tests/package-selection.nix {inherit self;};

    checks.x86_64-linux.rex-runs = rex.checks.x86_64-linux.runs;

    checks.x86_64-linux.initrd-ssh-unlock = import ./tests/initrd-ssh-unlock.nix {
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      nixpkgsPath = nixpkgs;
    };

    checks.aarch64-darwin.tailscale-home-server-daemon = let
      config = self.darwinConfigurations.macmini.config;
      pkgs = nixpkgs.legacyPackages.aarch64-darwin;
      script = config.launchd.daemons.tailscale-home-server.script;
      relayScript = config.launchd.daemons.epson-tm-m30-relay.script;
    in
      assert config.services.tailscale.enable;
      assert config.launchd.daemons.tailscaled.serviceConfig.RunAtLoad;
      assert config.launchd.daemons.tailscaled.serviceConfig.KeepAlive;
      assert builtins.hasAttr "tailscale-home-server" config.launchd.daemons;
      assert config.launchd.daemons.tailscale-home-server.serviceConfig.RunAtLoad;
      assert !(builtins.hasAttr "tailscale-home-server" config.launchd.user.agents);
      assert builtins.hasAttr "epson-tm-m30-relay" config.launchd.daemons;
      assert !(builtins.hasAttr "epson-tm-m30-relay" config.launchd.user.agents);
      assert nixpkgs.lib.hasInfix "--tls-terminated-tcp=443" script;
      assert nixpkgs.lib.hasInfix "tcp://127.0.0.1:19443" script;
      assert !(nixpkgs.lib.hasInfix "https+insecure://127.0.0.1:19443" script);
      assert nixpkgs.lib.hasInfix "10.42.9.7/32" script;
      assert nixpkgs.lib.hasInfix "TCP4-LISTEN:19443,bind=127.0.0.1" relayScript;
      assert nixpkgs.lib.hasInfix "OPENSSL:10.42.9.7:443,verify=0,nosni" relayScript;
        import ./tests/tailscale-home-server.nix {inherit pkgs;};

    checks.aarch64-darwin.znc-native-state = let
      config = self.darwinConfigurations.macmini.config;
      pkgs = nixpkgs.legacyPackages.aarch64-darwin;
      args = config.launchd.user.agents."macmini.znc".serviceConfig.ProgramArguments;
    in
      assert builtins.elem "--mount" args;
      assert builtins.elem "type=bind,source=/Users/minitron/.local/state/znc,target=/home/user/.znc" args;
      assert !(builtins.elem "-v" args);
      assert builtins.elem "127.0.0.1:12345:6697" args;
        pkgs.runCommand "znc-native-state-check" {nativeBuildInputs = [pkgs.python3 pkgs.perl];} ''
          mkdir -p tests scripts
          cp ${./tests/test_znc_savebuff_metadata.py} tests/test_znc_savebuff_metadata.py
          cp ${./scripts/znc-savebuff-metadata.pl} scripts/znc-savebuff-metadata.pl
          python tests/test_znc_savebuff_metadata.py
          touch "$out"
        '';

    # NixOS configurations
    nixosConfigurations = {
      system76 = nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit inputs username githubUsername gitGpgKey gitName gitEmail;
          homeDir = "/home/${username}";
          hostname = "system76";
        };
        system = "x86_64-linux"; # or aarch64-linux if you're on ARM
        modules = [
          {
            nixpkgs = {
              overlays = commonOverlays;
              config.allowUnfree = true;
            };
          }
          ./hosts/base/configuration.nix
          ./hosts/linux/configuration.nix
          ./hosts/linux/system76/configuration.nix
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.extraSpecialArgs = {
              inherit inputs username githubUsername gitGpgKey gitName gitEmail;
              homeDir = "/home/${username}";
              hostname = "system76";
            };
            home-manager.users.${username}.imports = [
              dotfiles.homeManagerModules.default
              dotvimWithAwsLc.homeManagerModules.default
              ./home/default.nix
              ./home/hosts/linux/default.nix
            ];
          }
        ];
      };
    };

    # macOS configurations
    darwinModules.coredns = import ./modules/coredns.nix;

    darwinConfigurations = {
      # M4 Max MacBook Pro
      macinator = nix-darwin.lib.darwinSystem {
        specialArgs = {
          inherit inputs username githubUsername gitGpgKey gitName gitEmail tplIpPrefix tplResolverFile;
          homeDir = "/Users/${username}";
          hostname = "macinator";
        };
        system = "aarch64-darwin";
        modules = [
          {
            nixpkgs = {
              overlays = commonOverlays;
              config.allowUnfree = true;
            };
          }
          ./hosts/base/configuration.nix
          ./hosts/darwin/configuration.nix
          ./hosts/darwin/macinator.nix
          ./hosts/darwin/resolver-tpl.nix
          home-manager.darwinModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.extraSpecialArgs = {
              inherit inputs username githubUsername gitGpgKey gitName gitEmail tplIpPrefix tplResolverFile;
              homeDir = "/Users/${username}";
              hostname = "macinator";
            };
            home-manager.users.${username}.imports = [
              dotfiles.homeManagerModules.default
              dotvimWithAwsLc.homeManagerModules.default
              ./home/default.nix
              ./home/hosts/darwin/default.nix
            ];
          }
        ];
      };

      # M1 Mac Mini
      macmini = let
        username = "minitron";
        homeDir = "/Users/${username}";
        hostname = "macmini";
        system = "aarch64-darwin";
      in
        nix-darwin.lib.darwinSystem {
          system = system;

          specialArgs = {
            inherit inputs username githubUsername gitGpgKey gitName gitEmail homeDir hostname tplIpPrefix tplResolverFile;
          };
          modules = [
            {
              nixpkgs = {
                overlays = commonOverlays;
                config.allowUnfree = true;
              };
            }
            self.darwinModules.coredns
            ./hosts/base/configuration.nix
            ./hosts/darwin/configuration.nix
            ./hosts/darwin/home-server.nix
            home-manager.darwinModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.extraSpecialArgs = {
                inherit inputs username githubUsername gitGpgKey gitName gitEmail homeDir hostname tplIpPrefix tplResolverFile;
              };
              home-manager.users.${username}.imports = [
                dotfiles.homeManagerModules.default
                dotvimWithAwsLc.homeManagerModules.default
                ./home/default.nix
                ./home/hosts/darwin/default.nix
              ];
            }
          ];
        };
    };
  };
}
