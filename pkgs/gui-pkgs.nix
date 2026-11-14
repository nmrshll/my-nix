{
  config.perSystem = { pkgs, l, inputs', ... }: {

    ownPkgs.herdr-app = {}:
      if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
      else pkgs.callPackage ./herdr-app/package.nix { };

    ownPkgs.herdr-paddock = {}:
      pkgs.callPackage ./herdr-paddock/package.nix { };

    ownPkgs.dbdelve = {}:
      if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
      else pkgs.callPackage ./dbdelve/package.nix { };

    ownPkgs.monocode = {}:
      if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
      else pkgs.callPackage ./monocode/package.nix { };

    # nixpkgs' orca is the GNOME screen reader, not the coding-agent app.
    ownPkgs.orca = {}:
      if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
      else pkgs.callPackage ./orca/package.nix { };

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

    ownPkgs.zed-delta = {}:
      if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
      else pkgs.callPackage ./zed-delta/package.nix { };

    ownPkgs.openspades = {}:
      if !pkgs.stdenv.hostPlatform.isDarwin then null
      else pkgs.callPackage ./games/openspades/package.nix { };

    ownPkgs.antigravity = {}:
      let
        versions."1.16.5-6703236727046144".sha256 = "sha256:1nc2fsd4hmlvh1b5vh0ndffy6q7xng9xdb931c0dzkpz190alr0z";
        mkPkg = { version ? "1.16.5-6703236727046144", ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              url = pkgs.lib.forSystem {
                aarch64-darwin = "https://edgedl.me.gvt1.com/edgedl/release2/j0qc3/antigravity/stable/${version}/darwin-arm/Antigravity.dmg";
              };
              sha256 = versions.${version}.sha256;
              src = pkgs.fetchurl { inherit url sha256; };
            in
            pkgs.lib.darwin.installDmg {
              inherit version url;
              sha256 = versions.${version}.sha256;
              appname = "Antigravity";
              meta = { description = "AI-powered IDE"; homepage = "https://antigravity.google/"; };
              passthru = { inherit versions mkPkg src; };
            };
      in
      mkPkg { };

    ownPkgs.anytype = {}:
      let
        versions."0.54.37-alpha".sha256 = "1ggjj7fc2qivlx0ywsxasnp8qf3ciqfk6bp3iicirl2ski3jqp95";
        versions."0.53.1".sha256 = "0v49qj232mkpx54z99nbmiafkvagkhk2xy8h8yyz95jizklhbh6g";
        versions."0.52.4".sha256 = "05syxapx4i5qrr2l5f12vs6wn74zixqn2d83mz0lxlhyi7x635kp";
        versions."0.47.3".sha256 = "1xs52cnr81fzqg4cp7cbvmlnjgi548nv8sxbvdsd4gvl3v09c3qj";
        mkPkg = { version ? (l.latest versions), ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              url = pkgs.lib.forSystem {
                aarch64-darwin = "https://anytype-release.fra1.cdn.digitaloceanspaces.com/Anytype-${version}-mac-arm64.dmg";
              };
              sha256 = versions.${version}.sha256;
              src = pkgs.fetchurl { inherit url sha256; };
            in
            pkgs.lib.darwin.installDmg {
              inherit version url;
              sha256 = versions.${version}.sha256;
              appname = "AnyType";
              meta = { description = "A space for your thoughts, private, local, p2p & open"; homepage = "https://anytype.io/"; };
              passthru = { inherit versions mkPkg src; };
            };
      in
      mkPkg { };

    ownPkgs.beeper = {}:
      let
        versions."4.3.0".sha256 = "18xxz7wk862pikm2v4wzfx9mdhfkhylh0n5pqdyxzmrkr23hjn1g";
        versions."4.2.532".sha256 = "05indiqrfwsj6fx85l02ky57hf7kjkkkaic67i8wv4l9n3j4cvnj";
        versions."4.0.779".sha256 = "1z9z5aswx1fh2z8pd5761z4db6q8z4mbl4vshfh5wy055l0gvvp4";
        mkPkg = { version ? (l.latest versions), ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              appname = "Beeper";
              url = pkgs.lib.forSystem {
                aarch64-darwin = "https://beeper-desktop.download.beeper.com/builds/Beeper-${version}-arm64-mac.zip";
                x86_64-linux = "https://download.beeper.com/versions/${version}/linux/appImage/x64";
              };
              src = builtins.fetchurl { inherit url; sha256 = versions.${version}.sha256; };
            in
            pkgs.stdenvNoCC.mkDerivation {
              inherit version src;
              pname = l.slugify appname;
              nativeBuildInputs = [ pkgs.undmg ];
              buildInputs = [ pkgs.unzip ];
              unpackCmd = ''set -x
                echo "File to unpack: $curSrc"
                if ! [[ "$curSrc" =~ \.zip$ ]]; then echo "[ERROR] Expected a zip file"; return 1; fi
                runHook preUnpack
                echo "Unzipping $src to $PWD"
                unzip $src
                runHook postUnpack
              '';
              phases = [
                "unpackPhase"
                "installPhase"
              ];
              installPhase = ''
                mkdir -p "$out/Applications/${appname}.app"
                cp -a ./. "$out/Applications/${appname}.app/"
              '';
              passthru = { inherit versions mkPkg src; };
              meta = { description = "All your chats in one app"; homepage = "https://beeper.com"; };
            };
      in
      mkPkg { };

    ownPkgs.opencode-desktop = {}:
      let
        versions."1.2.27".sha256 = "1j6hp4pqm2rdz3s8j08ihylkhdgnb5kanxlkyqpshkf1d6dr0bha";
        mkPkg = { version ? "1.2.27", ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              appname = "opencode";
              src = builtins.fetchurl {
                url = "https://github.com/anomalyco/opencode/releases/download/v${version}/opencode-desktop-darwin-aarch64.app.tar.gz";
                sha256 = versions.${version}.sha256;
              };
              sharedDrvAttrs = {
                inherit version src;
                pname = appname;
                meta = {
                  description = "AI-powered code editor and terminal";
                  homepage = "https://opencode.ai";
                  platforms = [ "aarch64-darwin" ];
                };
              };
            in
            if pkgs.stdenv.hostPlatform.isDarwin then
              pkgs.stdenvNoCC.mkDerivation
                (sharedDrvAttrs // {
                  buildInputs = [ pkgs.bzip2 ];
                  unpackCmd = ''
                    echo "File to unpack: $curSrc"
                    tar -xf "$curSrc"
                  '';
                  installPhase = ''
                    mkdir -p "$out/Applications/${appname}.app"
                    cp -a ./. "$out/Applications/${appname}.app/"
                  '';
                  passthru = { inherit versions mkPkg src; };
                })
            else throw "Unsupported system: ${pkgs.stdenv.hostPlatform.system}";
      in
      mkPkg { };


    ownPkgs.open-codesign = {}:
      let
        versions."0.2.1".sha256 = "sha256-norDYqef2+kpkT09X7KWsLgD/nstaA0dD3G348Cq7XA=";
        mkPkg = { version ? (l.latest versions), ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              url = "https://github.com/OpenCoworkAI/open-codesign/releases/download/v${version}/open-codesign-${version}-arm64.dmg";
              sha256 = versions.${version}.sha256;
              src = pkgs.fetchurl { inherit url sha256; };
            in
            pkgs.lib.darwin.installDmg {
              inherit version url;
              sha256 = versions.${version}.sha256;
              appname = "Open CoDesign";
              meta = {
                description = "Open-source, local-first AI design agent (alternative to v0, Lovable, Bolt.new)";
                homepage = "https://opencoworkai.github.io/open-codesign/";
              };
              passthru = { inherit versions mkPkg src; };
            };
      in
      mkPkg { };

    ownPkgs.augment-intent = {}:
      let
        versions."latest".sha256 = "03wkfzgf2k3nfikjrjsax8zf4j546w45cbnig66jhwsjaxiijlbj";
        mkPkg = { version ? "latest", ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              arch = if pkgs.stdenv.hostPlatform.isAarch64 then "arm64" else "x86_64";
              url = "https://cdn.augmentcode.com/stable/Intent-latest-${arch}.dmg";
              sha256 = versions.${version}.sha256;
              src = pkgs.fetchurl { inherit url sha256; };
            in
            pkgs.lib.darwin.installDmg {
              inherit version url;
              sha256 = versions.${version}.sha256;
              appname = "Intent by Augment";
              meta = {
                description = "AI-powered code completion and refactoring";
                homepage = "https://intent.ai";
                platforms = [ "aarch64-darwin" ];
              };
              passthru = { inherit versions mkPkg src; };
            };
      in
      mkPkg { };

    # ownPkgs.ferdium =
    #   let
    #     version = "7.0.0";
    #     url = localLib.forSystem {
    #       aarch64-darwin = "https://github.com/ferdium/ferdium-app/releases/download/v${version}/Ferdium-mac-${version}-arm64.dmg";
    #     };
    #     src = localLib.forSystem {
    #       aarch64-darwin = { inherit url; sha = "sha256:1l89vpyx3pas1gij3a0cblbsda0m1vjv289wf8g6x9dq9kkrgxcj"; };
    #     };
    #   in
    #   localLib.installDmg {
    #     inherit url version; sha256 = src.sha;
    #     appname = "Ferdium";
    #     meta = { description = "All your services in one place built by the community"; homepage = "https://ferdium.org"; };
    #   };

    ownPkgs.transmission = {}:
      let
        versions."4.0.6".sha256 = "sha256:06kw4zkn6a3hd8s66hk77v4k0b7z7mn5h0y69hwgbhp0abqmg676";
        mkPkg = { version ? "4.0.6", ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              url = "https://github.com/transmission/transmission/releases/download/${version}/Transmission-${version}.dmg";
              sha256 = versions.${version}.sha256;
              src = pkgs.fetchurl { inherit url sha256; };
            in
            pkgs.lib.darwin.installDmg {
              inherit version url;
              sha256 = versions.${version}.sha256;
              appname = "Transmission";
              meta = { description = "Cross-platform BitTorrent client"; homepage = "https://transmissionbt.com"; };
              passthru = { inherit versions mkPkg src; };
            };
      in
      mkPkg { };

    ownPkgs.finicky = {}:
      let
        versions."4.1.4".sha256 = "sha256:13ayk8jslvxdqaba1ay2kr3hw0g2hr4lpadll9cv4zglz94xj81b";
        mkPkg = { version ? "4.1.4", ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              url = {
                aarch64-darwin = "https://github.com/johnste/finicky/releases/download/v${version}/Finicky.dmg";
              }.${pkgs.stdenv.hostPlatform.system};
              sha256 = versions.${version}.sha256;
              src = pkgs.fetchurl { inherit url sha256; };
            in
            pkgs.lib.darwin.installDmg {
              inherit url version;
              sha256 = versions.${version}.sha256;
              appname = "Finicky";
              meta = { description = "A macOS app for customizing which browser to start"; homepage = "https://github.com/johnste/finicky"; };
              passthru = { inherit versions mkPkg src; };
            };
      in
      mkPkg { };

    ownPkgs.comfy-ui = {}:
      if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null else
      pkgs.callPackage ./comfy-ui/package.nix {
        comfyui = pkgs.callPackage ./comfy-ui/backend.nix {
          upstream = inputs'.nixpkgs-unstable.legacyPackages.comfyui;
        };
      };
    ownPkgs.comfy-ui-model-downloader = {}: pkgs.callPackage ./comfy-ui/downloader.nix { };

    # ABANDONED
    # ownPkgs.ito = { pkgs, version ? "0.9.0" }:
    #   let
    #     versionHashes = {
    #       aarch64-darwin."0.9.0" = "sha256:0ii3mgknaxyrk7xamzn6sqp2828v2rsq8w38s4yqrkfhs53aclq6";
    #     }.${pkgs.stdenv.hostPlatform.system};
    #     url = {
    #       aarch64-darwin = "https://github.com/heyito/ito/releases/download/v${version}/Ito-Installer.dmg";
    #     }.${pkgs.stdenv.hostPlatform.system};
    #   in
    #   localLib.installDmg {
    #     inherit url version;
    #     sha256 = versionHashes.${version};
    #     appname = "Ito";
    #     meta = { source = "https://github.com/heyito/ito"; description = "Type with your Voice"; homepage = "https://www.ito.ai/"; };
    #   };

    # ABANDONED
    # ownPkgs.tome = { pkgs, version ? "0.2.0" }:
    #   let
    #     versionHashes = {
    #       aarch64-darwin."0.2.0" = "sha256:1z1rxb0xavi9idf100i7mimsrgkivyh860818yy9zbryy2af2dv8";
    #     }.${pkgs.stdenv.hostPlatform.system};
    #     url = {
    #       aarch64-darwin = "https://github.com/joshkotrous/tome/releases/download/v${version}/tome-mac-arm64.dmg";
    #     }.${pkgs.stdenv.hostPlatform.system};
    #   in
    #   localLib.installDmg {
    #     inherit url version;
    #     sha256 = versionHashes.${version};
    #     appname = "Tome";
    #     meta = { source = "https://github.com/joshkotrous/tome"; description = "AI-native database client that translates natural language into perfect queries"; homepage = "https://tome.lang/"; };
    #   };

    ownPkgs.kdeConnect = {}:
      let
        versions."26.04.2".sha256 = "066pa91fynk4nml262i4hcmilxblbk85kyfd9fdgymgb2xj45gp2"; # TODO: fill in actual hash
        # versions."5415".sha256 = "1q3dsgnr6v1dwvffllfin19h7qq516da7iiqyxc0fkf71f1jvy70";

        mkPkg = { version ? (l.latest versions), ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              url = pkgs.lib.forSystem {
                aarch64-darwin = "https://download.kde.org/stable/release-service/${version}/macos/kdeconnect-kde-macos-clang-arm64.dmg";
              };
            in
            pkgs.lib.darwin.installDmg {
              inherit version url;
              sha256 = versions.${version}.sha256;
              appname = "KDE Connect";
              meta = { source = "https://invent.kde.org/explore/groups"; description = "Enabling communication between all your devices"; homepage = "https://kdeconnect.kde.org/"; };
              passthru = { inherit versions mkPkg; };
            };
      in
      mkPkg { };

    # ownPkgs.lulu =
    #   let
    #     versions."4.2.0".sha256 = "1yl75hw5psblcb6biwxdp2mjp3n4dclyaj961mh3f6v8bya6ylcj";
    #     versions."3.1.5".sha256 = "eFrOZv6KSZlmLtyPORrD2Low/e7m7HU1WeuT/w8Us7I=";
    #     mkPkg = { version ? "4.2.0", ... }:
    #       let
    #         appName = "LuLu";
    #         pname = lib.toLower appName;
    #       in
    #       pkgs.stdenv.mkDerivation {
    #         inherit pname version;
    #         src = fetchurl {
    #           url = "https://github.com/objective-see/LuLu/releases/download/v${version}/LuLu_${version}.dmg";
    #           sha256 = versions.${version}.sha256;
    #         };
    #         sourceRoot = ".";
    #         nativeBuildInputs = [ pkgs.makeWrapper pkgs.undmg ];
    #
    #         installPhase = ''
    #           mkdir -p $out/Applications
    #           cp -r *.app $out/Applications
    #           # makeWrapper $out/Applications/${appName}.app/Contents/MacOS/${appName} $out/bin/${pname}
    #         '';
    #
    #         meta = with lib; {
    #           description = "LuLu is the free open-source macOS firewall";
    #           homepage = "https://github.com/objective-see/LuLu";
    #           license = licenses.gpl3Only;
    #           maintainers = [ ];
    #           platforms = platforms.darwin;
    #           sourceProvenance = [ sourceTypes.binaryNativeCode ];
    #           mainProgram = pname;
    #         };
    #       };
    #   in
    #   mkPkg { };

    ownPkgs.lulu-installer = {}:
      let
        versions."4.2.0".sha256 = "1yl75hw5psblcb6biwxdp2mjp3n4dclyaj961mh3f6v8bya6ylcj";
        mkPkg = { version ? "4.2.0", ... }:
          let
            src = builtins.fetchurl {
              url = "https://github.com/objective-see/LuLu/releases/download/v${version}/LuLu_${version}.dmg";
              sha256 = versions.${version}.sha256;
            };
            install-script = pkgs.writeText "install-lulu" ''
              set -euo pipefail # cleanup called on fail

              if [ -d "/Applications/LuLu.app" ]; then
                installed_version=$(defaults read /Applications/LuLu.app/Contents/Info.plist CFBundleShortVersionString)
                if [ "${version}" = "$installed_version" ]; then exit 0; fi
              fi

              MOUNT_POINT="/tmp/LuLu_Mount_$$"
              cleanup() {
                if [ -d "$MOUNT_POINT" ]; then
                  hdiutil detach "$MOUNT_POINT" -quiet 2>/dev/null || true
                  rm -rf "$MOUNT_POINT"
                fi
              }
              trap cleanup EXIT

              mkdir -p "$MOUNT_POINT"
              hdiutil attach "${src}" -mountpoint "$MOUNT_POINT" -nobrowse -quiet
              sudo cp -R "$MOUNT_POINT/LuLu.app" /Applications/
            '';
          in
          # writeShellScriptBin doesn't expose version to caller -> mkDerivation
          pkgs.stdenvNoCC.mkDerivation {
            pname = "install-lulu";
            inherit version src;
            dontUnpack = true; # default is undmg
            sourceRoot = "."; # Prevent unpack errors
            installPhase = ''
              runHook preInstall
              mkdir -p $out/bin
              cat ${install-script} > $out/bin/install-lulu
              chmod +x $out/bin/install-lulu
              runHook postInstall
            '';
            passthru = { inherit versions mkPkg src; };
          };
      in
      mkPkg { };

    ownPkgs.launchd-ui = {}:
      let
        versions."1.0.9".sha256 = "11a03f7a9f1e17685943ad243f08dc86337df1c5a19dc75062804e45d0c41272";
        mkPkg = { version ? "1.0.9", ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              url = "https://github.com/azu/launchd-ui/releases/download/v${version}/launchd-ui_${version}_aarch64.dmg";
              sha256 = versions.${version}.sha256;
              src = pkgs.fetchurl { inherit url sha256; };
            in
            pkgs.lib.darwin.installDmg {
              inherit url version sha256;
              appname = "launchd-ui";
              meta = {
                source = "https://github.com/azu/launchd-ui";
                description = "A GUI application for managing macOS launchd agents and daemons";
                homepage = "https://github.com/azu/launchd-ui";
              };
              passthru = { inherit versions mkPkg src; };
            };
      in
      mkPkg { };

    ownPkgs.frame = {}:
      let
        versions."0.30.0".sha256 = "sha256:1b66a4lxbzdyyyzslqkxhsdfm0dzvpkkcgnqqipwiqghff1901zp";
        mkPkg = { version ? "0.30.0", ... }:
          if pkgs.stdenv.hostPlatform.system != "aarch64-darwin" then null
          else
            let
              url = "https://github.com/66HEX/frame/releases/download/${version}/Frame-aarch64.dmg";
              sha256 = versions.${version}.sha256;
              src = pkgs.fetchurl { inherit url sha256; };
            in
            pkgs.lib.darwin.installDmg {
              inherit version url;
              sha256 = versions.${version}.sha256;
              appname = "Frame";
              meta = {
                description = "A macOS menu bar utility";
                homepage = "https://github.com/66HEX/frame";
                platforms = [ "aarch64-darwin" ];
              };
              passthru = { inherit versions mkPkg src; };
            };
      in
      mkPkg { };
  };
}
