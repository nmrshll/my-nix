{
  config.perSystem = { pkgs, l, ... }: {
    ownPkgs.openage = {}:
      if !pkgs.stdenv.hostPlatform.isUnix then null
      else pkgs.callPackage ./games/openage.nix { };

    ownPkgs.openclonk = {}:
      if !pkgs.stdenv.hostPlatform.isDarwin then null
      else pkgs.callPackage ./games/openclonk.nix { };

    ownPkgs.urbanterror = {}:
      if !pkgs.stdenv.hostPlatform.isDarwin then null
      else pkgs.callPackage ./games/urbanterror.nix { };

    ownPkgs.warsow = {}:
      if !pkgs.stdenv.hostPlatform.isDarwin then null
      else pkgs.callPackage ./games/warsow.nix { };

    ownPkgs.openspades = {}:
      if !pkgs.stdenv.hostPlatform.isDarwin then null
      else pkgs.callPackage ./games/openspades.nix { };
  };
}
