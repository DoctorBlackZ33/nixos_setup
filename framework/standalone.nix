# Convert a native Hjem user to the configuration consumed by `hjem standalone`.
{ lib, framework, inputs }:
{ modules, homeModules, pkgs, facts, user, home, moduleArgs }:
let
  hjem-lib = inputs.hjem.hjem-lib.${facts.platform};
  shadowedArgs = framework.modules.shadowedArgs moduleArgs;

  cfg = (lib.evalModules {
    class = "hjem";
    specialArgs = moduleArgs // {
      inherit hjem-lib pkgs facts framework inputs;
      name = user;
      secretsDirectory = null;
    };
    modules = [ (inputs.hjem.outPath + "/modules/common/user.nix") ]
      ++ lib.attrValues modules
      ++ homeModules
      ++ [
        { inherit user; directory = home; clobberFiles = lib.mkDefault false; }
        {
          # The standalone manifest has no environment field. Systemd user
          # sessions read this file; fish also gets exports from its module.
          xdg.config.files."environment.d/60-home.conf" = lib.mkIf (cfg.environment.sessionVariables != { }) {
            text = lib.concatStrings (lib.mapAttrsToList
              (name: value: "${name}=${builtins.toJSON (hjem-lib.toEnv value)}\n")
              cfg.environment.sessionVariables);
          };
        }
      ];
  }).config;

  # Keep the manifest order used by Hjem on NixOS.
  files = lib.concatMap
    (group: lib.filter (file: file.enable) (lib.attrValues group)) [
    cfg.files
    cfg.xdg.cache.files
    cfg.xdg.config.files
    cfg.xdg.data.files
    cfg.xdg.state.files
  ];
  targetKey = file: lib.concatStringsSep "/" (lib.filter
    (component: component != "" && component != ".") (lib.splitString "/" file.target));
  duplicates = lib.attrNames (lib.filterAttrs (_: matches: builtins.length matches > 1)
    (lib.groupBy targetKey files));

  errors = map (assertion: assertion.message)
    (lib.filter (assertion: !assertion.assertion) cfg.assertions);
  profile = "${cfg.user} profile";

  configuration =
    if !cfg.enable then {
      manifest = { version = 3; files = [ ]; };
      packages = [ ];
    }
    else if errors != [ ] then
      throw (lib.concatStringsSep "\n" ([ "Failed assertions:" ] ++ map (error: "- ${profile}: ${error}") errors))
    else if duplicates != [ ] then
      throw "${profile}: duplicate file targets: /${lib.concatStringsSep ", /" duplicates}"
    else
      lib.foldr lib.warn {
        manifest = { version = 3; files = map hjem-lib.fileToJson files; };
        inherit (cfg) packages;
      } (map (warning: "${profile}: ${warning}") cfg.warnings);
in
assert lib.assertMsg (shadowedArgs == [ ])
  "moduleArgs would shadow reserved arguments: ${lib.concatStringsSep ", " shadowedArgs}";
{
  inherit configuration;
  requires = if cfg.enable then cfg.homeMod.requires else framework.contract.evalRequires { };

  # Keep the sources (including directories) and packages in the check closure.
  closure = pkgs.linkFarm "home-${user}-${facts.name}" (
    lib.imap0 (index: file: { name = "files/${toString index}"; path = file.source; })
      (lib.filter (file: file ? source) configuration.manifest.files)
    ++ lib.imap0 (index: package: { name = "packages/${toString index}"; path = package; }) configuration.packages
  );
}
