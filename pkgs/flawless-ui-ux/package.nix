{ lib, buildNpmPackage, fetchurl, nodejs_24 }:

buildNpmPackage rec {
  pname = "flawless-ui-ux";
  version = "3.0.0";
  nodejs = nodejs_24;
  src = fetchurl {
    url = "https://registry.npmjs.org/flawless-ui-ux/-/flawless-ui-ux-${version}.tgz";
    hash = "sha512-3niZGXGP/chmMFdCqhvLbtS+KoHN01WdYj1QJoP8Tpq+C8PKvRsQepzMz6ZN4bVdQkDOvd5JDBlj2847f/NEcQ==";
  };

  patches = [ ./skill.patch ];
  postPatch = "cp ${./package-lock.json} package-lock.json";
  npmDepsHash = "sha256-P8WRJFiIRQnb5i/WPXC1Dv1zpvgJrCJI/YXU80sHW7s=";
  npmFlags = [ "--ignore-scripts" ];
  dontNpmBuild = true;
  passthru.skillDir = "lib/node_modules/${pname}/skills/${pname}";

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    test -f "$out/${passthru.skillDir}/SKILL.md"
    test -f "$out/${passthru.skillDir}/references/inspection.md"
    "$out/bin/flawless-ui-ux" --version | grep -F '${version}'
    "$out/bin/flawless-ui-ux" context --project . --format json >/dev/null
    runHook postInstallCheck
  '';

  meta = {
    description = "UI design skill and local inspection CLI for coding agents";
    homepage = "https://github.com/smokeeaasd/flawless-ui-ux";
    license = lib.licenses.mit;
    mainProgram = pname;
  };
}
