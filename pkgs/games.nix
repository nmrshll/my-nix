{
  config.perSystem = { pkgs, l, ... }: {
    ownPkgs.openage = {}:
      if !pkgs.stdenv.hostPlatform.isUnix then null
      else pkgs.callPackage ./games/openage/package.nix { };

    ownPkgs.openclonk = {}:
      if !pkgs.stdenv.hostPlatform.isDarwin then null
      else pkgs.callPackage ./games/openclonk/package.nix { };

    ownPkgs.urbanterror = {}:
      if !pkgs.stdenv.hostPlatform.isDarwin then null
      else pkgs.callPackage ./games/urbanterror/package.nix { };

    ownPkgs.warsow = {}:
      if !pkgs.stdenv.hostPlatform.isDarwin then null
      else pkgs.callPackage ./games/warsow/package.nix { };

    ownPkgs.openspades = {}:
      if !pkgs.stdenv.hostPlatform.isDarwin then null
      else pkgs.callPackage ./games/openspades/package.nix { };
  };
}
