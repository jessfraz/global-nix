{
  self,
  lib,
  runCommand,
}: let
  hasKiCad = lib.any (package: lib.hasPrefix "kicad" (package.pname or package.name));
  hasOrcaSlicer = lib.any (package: lib.hasPrefix "orca-slicer" (package.pname or package.name));
  haCliNames = ["ha-shop" "haas-stats" "ha-packages" "ha-maintenance" "ha-filevault" "ha-downloads" "ha-closet" "ha-utilities" "ha-mail" "ha-property"];
  hasHaClis = system: packages:
    lib.all (name: lib.any (package: package.outPath == self.packages.${system}.${name}.outPath) packages) haCliNames;
  hasCliCache = system: let
    packages = self.packages.${system};
    cliPaths = map (pkg: pkg.outPath) (builtins.attrValues packages.ci-cli-cache.entries);
    expected = map (name: packages.${name}.outPath) (haCliNames ++ ["zoo"]);
  in
    lib.sort builtins.lessThan cliPaths
    == lib.sort builtins.lessThan expected
    && lib.any (pkg: pkg.outPath == packages.ci-cli-cache.outPath) (builtins.attrValues packages.ci-cache.entries);
  hasSharedBundle = system: packages:
    lib.any (package: package.outPath == self.packages.${system}.default.outPath) packages;
  sharedPackages = self.packages.aarch64-darwin.default.paths;
  laptopPackages = self.darwinConfigurations.macinator.config.environment.systemPackages;
  serverPackages = self.darwinConfigurations.macmini.config.environment.systemPackages;
  linuxPackages = self.nixosConfigurations.system76.config.environment.systemPackages;
in
  assert hasCliCache "aarch64-darwin";
  assert hasCliCache "x86_64-linux";
  assert hasHaClis "aarch64-darwin" sharedPackages;
  assert hasHaClis "x86_64-linux" self.packages.x86_64-linux.default.paths;
  assert hasSharedBundle "aarch64-darwin" laptopPackages;
  assert hasSharedBundle "aarch64-darwin" serverPackages;
  assert hasSharedBundle "x86_64-linux" linuxPackages;
  assert !hasKiCad sharedPackages;
  assert hasKiCad laptopPackages;
  assert !hasKiCad serverPackages;
  assert hasKiCad linuxPackages;
  assert !hasOrcaSlicer sharedPackages;
  assert hasOrcaSlicer laptopPackages;
  assert !hasOrcaSlicer serverPackages;
  assert !hasOrcaSlicer linuxPackages;
    runCommand "package-selection-check" {} ''
      touch "$out"
    ''
