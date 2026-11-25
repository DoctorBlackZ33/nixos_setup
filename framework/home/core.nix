{ config, lib, framework, secretsDirectory, ... }:
let
  inherit (lib) mkOption types;

  userFiles = lib.concatMap builtins.attrValues [
    config.files
    config.xdg.cache.files
    config.xdg.config.files
    config.xdg.data.files
    config.xdg.state.files
  ];

  checkTarget = file:
    let
      # Hjem has already rejected an absolute suffix and prepended this root.
      target = lib.removePrefix "${file.relativeTo}/" file.target;
    in
    {
      assertion = target != "" && !(lib.elem ".." (lib.splitString "/" target));
      message = "homeMod: target '${target}' must be a nonempty path inside '${file.relativeTo}', without `..`.";
    };
in
{
  options.homeMod = {
    requires = mkOption {
      type = framework.contract.requiresType;
      description = "Capabilities this user configuration needs from the host (R4: capabilities, not packages).";
    };

    secretPath = mkOption {
      type = types.functionTo types.str;
      readOnly = true;
      default = name:
        if secretsDirectory == null then
          throw "homeMod: secret '${name}' has no runtime path because this host has no secrets backend"
        else
          "${secretsDirectory}/${name}";
      defaultText = lib.literalExpression ''name: "''${secretsDirectory}/''${name}"'';
      description = ''
        Runtime path of a secret requested with `homeMod.requires.secrets.<name>`
        (R8: a path, never the value).
      '';
    };
  };

  config = lib.mkIf config.enable {
    assertions = map checkTarget (lib.filter (file: file.enable) userFiles);
  };
}
