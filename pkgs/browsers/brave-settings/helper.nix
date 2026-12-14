{ pkgs, tools }:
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
  # Build this crate alone: the tools workspace includes unrelated media
  # clients and their dependencies. Keep these versions aligned with its lock.
  # Give the source a stable name and hash only the helper's files.
  src = builtins.path { path = "${crate}/src"; name = "brave-settings-src"; };
  source = pkgs.runCommand "brave-settings-source" { } ''
    mkdir -p "$out"
    cp -r ${src} "$out/src"
    cp ${manifest} "$out/Cargo.toml"
    cp ${./brave-settings.lock} "$out/Cargo.lock"
  '';
in pkgs.rustPlatform.buildRustPackage {
  pname = "brave-settings";
  version = crateManifest.package.version;
  src = source;
  cargoLock.lockFile = ./brave-settings.lock;
  nativeCheckInputs = [ pkgs.nodejs ];
  doCheck = true;
}
