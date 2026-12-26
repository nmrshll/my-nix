{ ... }:
let module = ../pkgs/media-curfew/module.nix;
in {
  flake.flakeModuleGroups.essentials.mediaCurfew = module;
}
