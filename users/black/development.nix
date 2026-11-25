# Development tools, on workstations only.
{ lib, pkgs, facts, ... }:
{
  config = lib.mkIf (facts.kind == "workstation") {
    packages = [ pkgs.lazygit ];

    homeMod.direnv.enable = true;
    homeMod.gh.enable = true;
  };
}
