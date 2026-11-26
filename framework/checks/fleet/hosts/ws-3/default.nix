# No users: the host itself enables audio.
{ ... }:
{
  imports = [ ../common/nixos.nix ];

  sysMod.audio.enable = true;
}
