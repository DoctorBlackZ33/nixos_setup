{
  description = "NixOS systems, Hjem homes and the deployment inventory";

  # The root flake pins dependencies for the fleet and framework checks.
  inputs = {
    # The one nixpkgs every host is built from.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    # Only reachable as `pkgs.unstable.<name>` (overlays/unstable.nix).
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    flake-parts.url = "github:hercules-ci/flake-parts";

    hjem = {
      url = "github:feel-co/hjem";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nvf = {
      url = "github:NotAShelf/nvf";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix-rekey = {
      url = "github:oddlama/agenix-rekey";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs @ { flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        flake-parts.flakeModules.modules
        ./framework/flake-module.nix
        ./checks.nix
      ];

      framework = {
        root = ./.;
        deployments = import ./deployments.nix;
        overlays = [ (import ./overlays/unstable.nix inputs.nixpkgs-unstable) ];

        # Secrets stay off until a master identity exists; then:
        #   secrets = {
        #     directory = ./secrets;
        #     masterIdentities = [ ./secrets/identities/yubikey.pub ];
        #     extraEncryptionPubkeys = [ "ssh-ed25519 AAAA... 1Password" ];
        #   };
      };
    };
}
