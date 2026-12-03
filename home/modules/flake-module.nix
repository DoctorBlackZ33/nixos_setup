{ config, inputs, ... }:

let
  modules = config.flake.modules.homeManager;
in {
  flake.modules.homeManager = {
    module-custom-commands = ./custom_commands.nix;
    module-desktop-tools = ./desktop-tools.nix;
    module-direnv = ./direnv.nix;
    module-fish = ./fish.nix;
    module-fuzzel = ./fuzzel.nix;
    module-kitty = ./kitty.nix;
    module-gh = ./gh.nix;
    module-git = ./git.nix;
    module-home-manager = ./home-manager.nix;
    module-hyprland = ./hyprland.nix;
    module-lazygit = ./lazygit.nix;
    module-mako = ./mako.nix;
    module-nvf = inputs.nvf.homeManagerModules.default;
    module-nvf-config = ./nvf.nix;
    module-omp = ./omp.nix;
    module-quickshell = ./quickshell.nix;
    module-tmux = ./tmux.nix;
    module-yazi = ./yazi.nix;
    module-zoxide = ./zoxide.nix;

    module-set-cli = {
      imports = [
        modules.module-custom-commands
        modules.module-direnv
        modules.module-fish
        modules.module-gh
        modules.module-git
        modules.module-home-manager
        modules.module-lazygit
        modules.module-nvf
        modules.module-nvf-config
        modules.module-yazi
        modules.module-zoxide
        modules.module-kitty
      ];
    };

    module-set = {
      imports = [
        modules.module-set-cli
        modules.module-desktop-tools
        modules.module-fuzzel
        modules.module-hyprland
        modules.module-mako
        modules.module-quickshell
      ];
    };
  };
}
