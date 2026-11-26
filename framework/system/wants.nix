# Merge enabled Hjem users' wants for the NixOS providers. Facts and the
# absence of a secrets backend are checked here, not by a provider.
{ config, options, lib, framework, facts, ... }:
let
  inherit (framework.capabilities) kinds checkWants;
  fields = lib.mapAttrs (_: kind: kind.parameters) kinds // { facts = { }; };
  users = lib.filterAttrs (_: user: user.enable) (config.hjem.users or { });

  collect = kind: lib.zipAttrs (lib.mapAttrsToList
    (user: cfg: lib.mapAttrs (_: parameters: {
      source = "user ${user}";
      inherit parameters;
    }) cfg.homeMod.wants.${kind})
    users);

  mergeEntries = kind: name: entries:
    let
      first = (builtins.head entries).parameters;
      sources = map (entry: entry.source) entries;
      fieldNames = lib.attrNames fields.${kind};
      conflict = lib.findFirst
        (field: lib.any (entry: entry.parameters.${field} != first.${field}) (builtins.tail entries))
        null
        fieldNames;
    in
    if conflict != null then
      throw "host '${facts.name}': ${kinds.${kind}.label} '${name}' is wanted with conflicting ${conflict} by ${lib.concatStringsSep ", " sources}"
    else {
      inherit sources;
      parameters = lib.getAttrs fieldNames first // {
        required = lib.any (entry: entry.parameters.required) entries;
      };
    };

  wanted = lib.mapAttrs (kind: _: lib.mapAttrs (mergeEntries kind) (collect kind)) fields;

  missingFact = value:
    value == null || value == false || value == [ ] || value == "" || value == { };
in
{
  options.sysMod.wanted = lib.mkOption {
    type = lib.types.raw;
    readOnly = true;
    description = ''
      Merged wants from enabled Hjem users, as
      `wanted.<kind>.<name> = { sources; parameters; }`.
    '';
  };

  config = lib.mkMerge [
    { sysMod.wanted = wanted; }
    (checkWants facts.name "facts" wanted.facts (path:
      if missingFact (lib.attrByPath (lib.splitString "." path) null facts)
      then "the host does not report it"
      else null))
    (lib.mkIf (!(options ? sysMod.secrets.directory))
      (checkWants facts.name "secrets" wanted.secrets (_: "no secrets backend is enabled")))
  ];
}
