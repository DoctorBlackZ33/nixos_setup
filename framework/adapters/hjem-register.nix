# Registers portable modules with Hjem. The extra modules and arguments
# define the user option type, so registration must not read Hjem users.
{ modules, moduleArgs }:
{ config, options, lib, facts, framework, inputs, ... }:
{
  hjem.extraModules = lib.attrValues modules;
  hjem.specialArgs = moduleArgs // {
    inherit facts framework inputs;
    secretsDirectory = if options ? sysMod.secrets.directory then config.age.secretsDir else null;
  };
}
