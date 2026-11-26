# Shared want kinds and their parameter schemas. Each system provider checks
# its own wants against the NixOS options it manages.
{ lib }:
let
  inherit (lib) mkOption types;
in
rec {
  kinds = {
    services = {
      label = "service";
      description = "System services that must be running, for example `services.pipewire = { };`.";
      parameters = { };
    };

    pam = {
      label = "PAM service";
      description = "PAM services the user authenticates through, for example `pam.hyprlock = { };`.";
      parameters = { };
    };

    portals = {
      label = "portal";
      description = "XDG desktop portal backends by short name, for example `portals.gtk = { };`.";
      parameters = { };
    };

    secrets = {
      label = "secret";
      description = "Secrets by name. Modules receive a runtime path, never the value.";
      parameters = {
        mode = mkOption {
          type = types.strMatching "[0-7]{4}";
          default = "0400";
          description = "File mode of the decrypted secret.";
        };
      };
    };
  };

  # Providers return null for a satisfied want or a reason it is unmet.
  checkWants = host: kind: wanted: unmetReason:
    let
      label = if kind == "facts" then "fact" else kinds.${kind}.label;
      missing = lib.concatLists (lib.mapAttrsToList
        (name: want:
          let
            reason = unmetReason name;
          in
          lib.optional (reason != null) {
            inherit (want.parameters) required;
            message = "host '${host}': ${label} '${name}' is wanted by ${lib.concatStringsSep ", " want.sources} but ${reason}";
          })
        wanted);
      severity = lib.partition (miss: miss.required) missing;
    in
    {
      assertions = lib.mkIf (wanted != { }) (map (miss: {
        assertion = false;
        inherit (miss) message;
      }) severity.right);
      warnings = map (miss: miss.message) severity.wrong;
    };
}
