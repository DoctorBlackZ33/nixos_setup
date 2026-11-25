# Registers portable modules with Hjem. Kept apart from the module that
# reads `config.hjem.users`: Hjem builds the users option type from
# `hjem.extraModules`, so one module doing both is a fixed-point cycle that
# silently yields empty requirements.
{ modules, moduleArgs }:
{ config, lib, facts, framework, inputs, ... }:
{
  hjem.extraModules = lib.attrValues modules;
  hjem.specialArgs = moduleArgs // {
    inherit facts framework inputs;
    inherit (config.contract) secretsDirectory;
  };
}
