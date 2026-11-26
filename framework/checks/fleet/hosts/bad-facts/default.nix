# Tries to change a fact from inside the system evaluation.
{ ... }:
{
  imports = [ ../common/nixos.nix ];

  _module.args.facts = { kind = "workstation"; };
}
