# Account assertions for every inventory user, even when Hjem is disabled
# for that user.
{ deployedUsers }:
{ config, lib, facts, ... }:
let
  account = name: config.users.users.${name} or { isNormalUser = false; isSystemUser = false; };
in
{
  # The inventory places a user on a host and the fleet builder brings the
  # account from users/<user>/account.nix. Without that file, say so instead
  # of leaving it to a NixOS error about user types.
  assertions = map
    (name: {
      assertion = (account name).isNormalUser || (account name).isSystemUser;
      message = ''
        host '${facts.name}': user '${name}' is deployed here but has no
        account. Add users/${name}/account.nix.
      '';
    })
    deployedUsers;
}
