{ config, lib, pkgs, ... }:

let
  cfg = config.myHome.kitty;
in {
  options.myHome.kitty.enable = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "Enable the native kitty configuration.";
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ pkgs.kitty ];
  };
}
