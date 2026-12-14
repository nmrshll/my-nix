{ pkgs, tools, craneLib }:
let
  crate = "${tools}/crates/brave-settings";
  crateManifest = builtins.fromTOML (builtins.readFile "${crate}/Cargo.toml");
  workspaceManifest = builtins.fromTOML (builtins.readFile "${tools}/Cargo.toml");
  manifest = (pkgs.formats.toml { }).generate "Cargo.toml" (crateManifest // {
    workspace = { };
    dependencies = pkgs.lib.mapAttrs (name: dependency:
      if builtins.isAttrs dependency && (dependency.workspace or false)
      then workspaceManifest.workspace.dependencies.${name}
      else dependency
    ) crateManifest.dependencies;
  });
  # Hash only the helper's files, independent of the tools checkout path.
  src = builtins.path { path = "${crate}/src"; name = "brave-settings-src"; };
  cargoLock = ./brave-settings.lock;
  mkSource = source: pkgs.runCommand "brave-settings-source" { } ''
    mkdir -p "$out"
    cp -r ${source} "$out/src"
    cp ${manifest} "$out/Cargo.toml"
    cp ${cargoLock} "$out/Cargo.lock"
  '';
  common = {
    pname = "brave-settings";
    version = crateManifest.package.version;
    cargoVendorDir = craneLib.vendorCargoDeps { inherit cargoLock; };
    strictDeps = true;
  };
  # The generated manifest is a derivation. Supply a stub directly so Crane
  # can prepare dependencies without evaluating a build or reading real sources.
  cargoArtifacts = craneLib.buildDepsOnly (common // {
    dummySrc = mkSource (pkgs.writeTextDir "main.rs" "fn main() {}");
    # Never cache the stub binary. Nix normalizes source timestamps, so Cargo
    # can otherwise mistake it for the real helper on the next build.
    preInstall = "cargo clean --release --package brave-settings";
  });
in craneLib.buildPackage (common // {
  inherit cargoArtifacts;
  src = mkSource src;
  nativeCheckInputs = [ pkgs.nodejs ];
  doCheck = true;
})
