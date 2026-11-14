{ pkgs, l, lib, system }:
with builtins;
let
        binaryPackage = {
  bundle,
  fd,
  fetchFromGitHub,
  fetchurl,
  lib,
  makeWrapper,
  nodejs_22,
  ripgrep,
  sourceHash,
  stdenvNoCC,
  version,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "pi-coding-agent";
  inherit version;

  src = fetchurl {
    url = "https://github.com/earendil-works/pi/releases/download/v${version}/pi-${bundle.target}.tar.gz";
    inherit (bundle) hash;
  };
  nativeBuildInputs = [ makeWrapper ];
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/libexec/pi" "$out/bin"
    cp -R . "$out/libexec/pi/"
    wrapProgram "$out/libexec/pi/pi" \
      --prefix PATH : ${lib.makeBinPath [ fd ripgrep ]} \
      --suffix PATH : ${lib.makeBinPath [ nodejs_22 ]}
    ln -s ../libexec/pi/pi "$out/bin/pi"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export PI_CODING_AGENT_DIR="$TMPDIR/pi-agent"
    test "$("$out/bin/pi" --version)" = "${version}"
    runHook postInstallCheck
  '';

  passthru = {
    assetPath = "libexec/pi";
    source = fetchFromGitHub {
      owner = "earendil-works";
      repo = "pi";
      tag = "v${finalAttrs.version}";
      hash = sourceHash;
    };
  };

  meta = {
    description = "Extensible AI coding agent CLI";
    homepage = "https://pi.dev/";
    changelog = "https://github.com/earendil-works/pi/releases/tag/v${version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "pi";
    platforms = [ "aarch64-darwin" "x86_64-darwin" ];
  };
});
        # The pinned nixpkgs inputs in nix-home lag this release.
        versions."1.5.0".sourceHash = "sha256-eH3RuypmXeayuZ9lEag6KW3m2LSM4bDc4ogyHxjZMNI=";
        versions."1.5.0".bundles = {
          aarch64-darwin = {
            target = "darwin-arm64";
            hash = "sha256-qb8NgtWNKn0zf0rkFxtfyev/5CUJUnqDE2TEtlrfLN8=";
          };
          x86_64-darwin = {
            target = "darwin-x64";
            hash = "sha256-9BsmzZoXVKviWeBaQh+zOwCTZ3nLB4PIk6Y4nRvS7g0=";
          };
        };
        versions."0.70.2" = { sha256 = "qqmJloTp3mWuZBGgpwoyoFyXx6QD8xhJEwCZb7xFabM="; npmDepsHash = "sha256-ImDvTC0Nm+IGYJuqjwUUfnOtA65uJvjlpP4h2Xt/2vE="; };
        versions."0.64.0" = { sha256 = "knCfmoTjq5RADkGRcX7AAxTBhW+2GL4pDtgvMH8pMoY="; npmDepsHash = "sha256-dzBmtAhm0X4TsKW9nwKVyhvYlMLphzNtKkDvubWQFPk="; };
        versions."0.58.3" = { sha256 = "3GrE60n+EY5G50iRrbH7R74e+LQIy1M9+huZTp0ZTns="; npmDepsHash = "sha256-EC5fXZTtBTRkYXLg5p4xWE/ghi2iw30XwnSqJs/PT8I="; };
        defaultVersion = l.latest (lib.filterAttrs (_: v: !(v ? bundles) || v.bundles ? ${system}) versions);
        mkPkg = { version ? defaultVersion, ... }:
          let
            vData = versions.${version};
            package = if vData ? bundles then
              pkgs.callPackage binaryPackage {
                inherit version;
                inherit (vData) sourceHash;
                bundle = vData.bundles.${system} or (throw "Unsupported Pi ${version} system: ${system}");
              }
            else mkLegacy version vData;
          in
          package.overrideAttrs (old: {
            passthru = (old.passthru or { }) // { inherit versions mkPkg; };
          });
        mkLegacy = version: vData:
          let
            src = pkgs.fetchFromGitHub {
              owner = "badlogic";
              repo = "pi-mono";
              tag = "v${version}";
              sha256 = "${vData.sha256}";
            };
          in
          pkgs.buildNpmPackage (finalAttrs: {
            pname = "pi-coding-agent";
            inherit version src;
            npmDepsHash = vData.npmDepsHash;
            npmWorkspace = "packages/coding-agent";

            # Skip native module rebuild for unneeded workspaces (e.g. canvas from web-ui)
            npmRebuildFlags = [ "--ignore-scripts" ];
            nativeBuildInputs = [
              pkgs.typescript-go
              pkgs.makeBinaryWrapper
            ];

            # Build workspace dependencies in order, then the coding-agent.
            # We invoke tsgo directly for workspace deps to skip pi-ai's
            # generate-models script which requires network access
            # (models.generated.ts is committed to the repo).
            buildPhase = ''
              runHook preBuild

              tsgo -p packages/ai/tsconfig.build.json
              tsgo -p packages/tui/tsconfig.build.json
              tsgo -p packages/agent/tsconfig.build.json
              npm run build --workspace=packages/coding-agent

              runHook postBuild
            '';

            # npm workspace symlinks in the output point into packages/ which
            # doesn't exist there. Replace runtime deps with built content and
            # delete the rest.
            postInstall = ''
              local nm="$out/lib/node_modules/pi-monorepo/node_modules"

              # Replace workspace deps needed at runtime with real copies
              for ws in @mariozechner/pi-ai:packages/ai \
                        @mariozechner/pi-agent-core:packages/agent \
                        @mariozechner/pi-tui:packages/tui; do
                IFS=: read -r pkg src <<< "$ws"
                rm "$nm/$pkg"
                cp -r "$src" "$nm/$pkg"
              done

              # Delete remaining workspace symlinks
              find "$nm" -type l -lname '*/packages/*' -delete

              # Clean up now-dangling .bin symlinks
              find "$nm/.bin" -xtype l -delete
            '';
            postFixup = "wrapProgram $out/bin/pi --prefix PATH : ${lib.makeBinPath [ pkgs.ripgrep ]}";

            doInstallCheck = true;
            nativeInstallCheckInputs = [
              pkgs.writableTmpDirAsHomeHook
              pkgs.pkgs.versionCheckHook
            ];
            versionCheckKeepEnvironment = [ "HOME" ];
            versionCheckProgram = "${placeholder "out"}/bin/pi";
            versionCheckProgramArg = "--version";

            # passthru.updateScript = nix-update-script { };
            passthru = { inherit src version; };

            meta = {
              description = "Coding agent CLI with read, bash, edit, write tools and session management";
              homepage = "https://shittycodingagent.ai/";
              downloadPage = "https://www.npmjs.com/package/@mariozechner/pi-coding-agent";
              changelog = "https://github.com/badlogic/pi-mono/blob/main/packages/coding-agent/CHANGELOG.md";
              mainProgram = "pi";
            };
          });
      in
      mkPkg { }
