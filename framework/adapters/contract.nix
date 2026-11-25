# NixOS contract wiring.
# Modules write `contract.requires` and `contract.provides`; this file merges
# the requests, reconciles, and turns the result into assertions and warnings.
{ config, lib, framework, facts, ... }:
let
  inherit (lib) mkOption types;
  inherit (framework) contract reconcile;
  cfg = config.contract;

  result = reconcile.reconcile {
    host = facts.name;
    inherit (cfg) requests provides;
    inherit facts;
  };
in
{
  options.contract = {
    facts = mkOption {
      type = contract.factsType;
      readOnly = true;
      description = ''
        Fixed host facts, set once by the fleet builder from
        hosts/<host>/facts.nix and the hardware report. They flow host -> user
        (R2) and are never derived from the user layer.
      '';
    };

    requires = mkOption {
      type = contract.requiresType;
      description = "Capabilities the system layer itself needs, for example audio on a workstation.";
    };

    provides = mkOption {
      type = contract.providesType;
      description = ''
        Capabilities this host supplies. Provider modules define entries from
        their own config; nothing else writes here.
      '';
    };

    secretsDirectory = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Where the secrets provider places decrypted secrets; null without one.";
    };

    requests = mkOption {
      type = types.attrsOf contract.requiresType;
      description = "Every requirement by source label. Adapters add the users they evaluate.";
    };

    wanted = mkOption {
      type = types.raw;
      readOnly = true;
      description = ''
        Merged view of `requests` for provider modules:
        `wanted.<kind>.<name> = { required; sources; }`.
      '';
    };
  };

  config = {
    contract.facts = facts;

    contract.requests.system = cfg.requires;

    contract.wanted = reconcile.merge cfg.requests;

    # Behind mkIf: reconcile reads the user layer, which must not be forced
    # while the module system is still collecting definitions.
    assertions = lib.mkIf (result.errors != [ ]) [
      {
        assertion = false;
        message = reconcile.report facts.name result.errors;
      }
    ];

    warnings = result.warnings;
  };
}
