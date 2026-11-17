{
  perSystem = { pkgs, system, ... }: {
    # Neither pinned nixpkgs input provides DBFlux.
    ownPkgs.dbflux = {}:
      if system == "aarch64-darwin" then pkgs.callPackage ./programming/dbflux.nix { }
      else null;
    ownPkgs.dbdelve = {}:
      if system == "aarch64-darwin" then pkgs.callPackage ./programming/dbdelve.nix { }
      else null;
    # Nightly Cargo enables the unstable lock-aware global cache GC command.
    # Reuse the official Cargo component pinned by Blaze without its full toolchain.
    ownPkgs.cargo-nightly = { }:
      if system == "aarch64-darwin" then pkgs.callPackage ./programming/cargo-nightly.nix { }
      else null;
    # The pinned nixpkgs Kache predates Blaze routing.
    ownPkgs.kache = { }: pkgs.callPackage ./programming/kache.nix { };
    # nixpkgs' blaze is a C++ math library.
    ownPkgs.blaze = { }:
      if system == "aarch64-darwin" then pkgs.callPackage ./programming/blaze.nix { }
      else null;
  };
}
