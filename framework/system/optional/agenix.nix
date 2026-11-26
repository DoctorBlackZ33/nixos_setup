# Provider for `secrets.<name>` on NixOS, backed by agenix + agenix-rekey.
#
# It lives outside the discovered module sets: the fleet builder imports it,
# together with both upstream modules, only when the config flake sets
# `framework.secrets`. The rekey module refuses to evaluate without a master
# identity, even on hosts that have no secret.
{ config, lib, framework, facts, ... }:
let
  inherit (lib) mkOption types;
  inherit (config.sysMod) wanted;
  inherit (framework.capabilities) checkWants;
  cfg = config.sysMod.secrets;

  file = name: cfg.directory + "/${name}.age";
  available = lib.filterAttrs (name: _: builtins.pathExists (file name)) wanted.secrets;

  owner = want: lib.removePrefix "user " (builtins.head want.sources);

  secretChecks = checkWants facts.name "secrets" wanted.secrets (name:
    if !(available ? ${name}) then "the ciphertext '${name}.age' is missing"
    else if !(config.age.secrets ? ${name}) then "the secret is not declared in agenix"
    else null);
in
{
  options.sysMod.secrets = {
    directory = mkOption {
      type = types.path;
      description = "Directory holding `<name>.age` and `rekeyed/<deployment>/`.";
    };
    masterIdentities = mkOption {
      type = types.listOf types.raw;
      default = [ ];
      description = "Passed to `age.rekey.masterIdentities` (identity stubs, no private key material).";
    };
    extraEncryptionPubkeys = mkOption {
      type = types.listOf types.raw;
      default = [ ];
      description = "Passed to `age.rekey.extraEncryptionPubkeys` (backup recipients).";
    };
  };

  config = {
    age.rekey = {
      storageMode = "local";
      localStorageDir = cfg.directory + "/rekeyed/${facts.name}";
      inherit (cfg) masterIdentities extraEncryptionPubkeys;
      hostPubkey = lib.mkIf (facts.hostKey != null) facts.hostKey;
    };

    age.secrets = lib.mapAttrs
      (name: want: {
        rekeyFile = file name;
        owner = lib.mkDefault (owner want);
        inherit (want.parameters) mode;
      })
      available;

    inherit (secretChecks) warnings;
    assertions = lib.mkMerge [
      secretChecks.assertions
      (lib.mkIf (wanted.secrets != { }) (
        # A second reader is invalid even when the ciphertext is missing.
        lib.mapAttrsToList
          (name: want: {
            assertion = builtins.length want.sources == 1;
            message = ''
              host '${facts.name}': secret '${name}' is wanted by ${lib.concatStringsSep ", " want.sources}.
              A secret has exactly one reader here; give each consumer its own secret.
            '';
          })
          wanted.secrets
        # User modules get `<secretsDir>/<name>`; a moved secret would make
        # that path wrong.
        ++ lib.mapAttrsToList
          (name: want: {
            assertion = config.age.secrets.${name}.path == "${config.age.secretsDir}/${name}";
            message = ''
              host '${facts.name}': secret '${name}' is wanted by ${lib.concatStringsSep ", " want.sources}.
              age.secrets.${name}.path must stay at its default; user modules are handed that path.
            '';
          })
          (lib.filterAttrs (name: _: config.age.secrets ? ${name}) available)
      ))
    ];
  };
}
