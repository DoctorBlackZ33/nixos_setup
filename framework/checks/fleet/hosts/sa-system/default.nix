# A standalone deployment must reject even a valid system module.
{ ... }:
{
  imports = [ ../common/nixos.nix ];
}
