{ pkgs, ... }:

let
  omp = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "omp";
    version = "19.2.1";
    src = pkgs.fetchurl {
      url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/omp-linux-x64";
      hash = "sha256-6Lk3+b8CO6oUe90wCtVCGvCm74sfNQxHqak9X8qU/so=";
    };
    dontUnpack = true;
    # The Bun executable embeds its application data; keep the binary unchanged.
    dontFixup = true;
    installPhase = ''
      install -Dm755 "$src" "$out/bin/omp"
    '';
    meta.mainProgram = "omp";
  };

  # The locked nixpkgs Node builds are older than REA 6.10.1 supports.
  nodeForRea = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "nodejs-for-rea";
    version = "22.23.4";
    src = pkgs.fetchurl {
      url = "https://nodejs.org/dist/v${version}/node-v${version}-linux-x64.tar.xz";
      hash = "sha256-GAW8015oFVWb0uuX20ONP9sOs6XmqXe3wbrcp2M36c4=";
    };
    dontFixup = true;
    installPhase = ''
      mkdir -p "$out"
      cp -a bin include lib share "$out/"
    '';
  };
in {
  home.packages = [ omp nodeForRea pkgs.chromium ];
  home.sessionVariables.PUPPETEER_EXECUTABLE_PATH = "${pkgs.chromium}/bin/chromium";
}
