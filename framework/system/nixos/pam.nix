# Provider for `pam.<service>`: creates the wanted services and checks the
# final PAM configuration.
{ config, lib, framework, facts, ... }:
let
  inherit (config.sysMod) wanted;
  inherit (framework.capabilities) checkWants;
in
{
  config = lib.mkMerge [
    {
      security.pam.services = lib.mkIf (wanted.pam != { }) (lib.mapAttrs (_: _: { }) wanted.pam);
    }
    (checkWants facts.name "pam" wanted.pam (name:
      if config.security.pam.services.${name}.enable or false then null else "the PAM service is not enabled"))
  ];
}
