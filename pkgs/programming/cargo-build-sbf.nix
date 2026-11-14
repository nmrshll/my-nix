{ pkgs, lib, craneLib, solana-platform-tools }:
let
  inherit (pkgs) stdenv;
in
rec {
          cargo-build-sbf-unwrapped =
            let
              versions."4.1.0" = {
                sha256 = "sha256-pqsR0vh2uixfyG3VgC1lFFgx+0/6UwKmWfNy+Et6H4s=";
                cargoHash = "";
              };
              mkPkg = { version ? "4.1.0" }:
                let
                  v = versions.${version};
                  src = pkgs.fetchFromGitHub {
                    owner = "anza-xyz";
                    repo = "cargo-build-sbf";
                    tag = "cargo-build-sbf@v${version}";
                    sha256 = v.sha256;
                  };
                  commonArgs = rec {
                    pname = "cargo-build-sbf";
                    inherit version src;
                    strictDeps = true;
                    cargoExtraArgs = "--bin=${pname}";
                    doCheck = false;
                    nativeBuildInputs = [ pkgs.protobuf pkgs.pkg-config pkgs.clang ];
                    buildInputs = [
                      pkgs.openssl
                      pkgs.rustPlatform.bindgenHook
                      pkgs.makeWrapper
                    ]
                    ++ lib.optionals stdenv.hostPlatform.isLinux [ pkgs.udev ]
                    ++ lib.optionals stdenv.hostPlatform.isDarwin [ pkgs.libcxx ];
                    PROTOC = "${pkgs.protobuf}/bin/protoc";
                    CXXFLAGS = "-std=c++11";
                    ROCKSDB_LIB_DIR = "${pkgs.rocksdb_8_11}/lib";
                    ROCKSDB_INCLUDE_DIR = "${pkgs.rocksdb_8_11}/include";
                    CPPFLAGS = lib.optionals stdenv.hostPlatform.isDarwin "-isystem ${lib.getDev pkgs.libcxx}/include/c++/v1";
                    LDFLAGS = lib.optionals stdenv.hostPlatform.isDarwin "-L${lib.getLib pkgs.libcxx}/lib";
                    OPENSSL_NO_VENDOR = 1;
                  };
                  cargoArtifacts = craneLib.buildDepsOnly commonArgs;
                in
                craneLib.buildPackage (commonArgs // {
                  inherit cargoArtifacts;
                  # preBuild = '' ${pkgs.tree}/bin/tree -a -L 4 . '';
                  patches = [ ./cargo-build-sbf_4.1+.patch ];
                  passthru = { inherit versions mkPkg src; };
                });
            in
            mkPkg { };

          cargo-build-sbf-wrapper =
            let
              versions = {
                "4.1.0" = { platform-tools-version = "1.54"; };
              };
              mkPkg = { version ? "4.1.0" }:
                let
                  v = versions.${version};
                  unwrapped = cargo-build-sbf-unwrapped;
                  platform-tools = solana-platform-tools.passthru.mkPkg { version = v.platform-tools-version; };
                in
                (pkgs.writeShellScriptBin "cargo-build-sbf" ''
                  SBF_SDK_PATH="${platform-tools}/bin/platform-tools-sdk/sbf"
                  PT_DIR="$SBF_SDK_PATH/dependencies/platform-tools"

                  for p in "$PT_DIR/rust" "$PT_DIR/rust/bin" "$PT_DIR/rust/bin/rustc" "$PT_DIR/rust/bin/cargo"; do
                      if [ ! -e "$p" ]; then
                          echo "ERROR: missing $p"
                          ls -la "$PT_DIR/" 2>/dev/null || echo "  (directory does not exist)"
                          ls -la "$PT_DIR/rust/bin/" 2>/dev/null || echo "  rust/bin does not exist"
                          exit 1
                      fi
                  done

                  required_flags=( "--no-rustup-override" "--skip-tools-install" )
                  seen_flags=""
                  extraArgs=()
                  cleanArgs=()
                  for arg in "$@"; do
                      if [ "$arg" = "build-sbf" ]; then
                          continue
                      fi
                      found=0
                      for flag in "''${required_flags[@]}"; do
                          if [ "$arg" = "$flag" ]; then
                              seen_flags="$seen_flags $flag"
                              found=1
                              break
                          fi
                      done
                      if [ "$found" = "0" ]; then
                          cleanArgs+=("$arg")
                      fi
                  done
                  for flag in "''${required_flags[@]}"; do
                      echo "$seen_flags" | grep -qw -- "$flag" || extraArgs+=("$flag")
                  done
                  export SBF_SDK_PATH
                  export SOLANA_PLATFORM_TOOLS_DIR="$PT_DIR"
                  export RUSTC="$PT_DIR/rust/bin/rustc"
                  set -x
                  exec ${unwrapped}/bin/cargo-build-sbf "''${cleanArgs[@]}" "''${extraArgs[@]}"
                '') // { passthru = { inherit versions mkPkg; }; };
            in
            mkPkg { };


}
