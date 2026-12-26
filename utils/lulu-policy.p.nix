{ ... }:
let module = ../pkgs/lulu-policy/module.nix;
in {
  flake.flakeModuleGroups.essentials.luluPolicy = module;
}
