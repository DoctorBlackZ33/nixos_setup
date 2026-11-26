# Provider for `services.pipewire`.
{ config, lib, framework, facts, ... }:
let
  inherit (config.sysMod) wanted;
  inherit (framework.capabilities) checkWants;
  cfg = config.sysMod.audio;
in
{
  options.sysMod.audio.enable = lib.mkEnableOption "PipeWire audio even without a user want";

  config = lib.mkMerge [
    (checkWants facts.name "services"
      (lib.filterAttrs (name: _: name == "pipewire") wanted.services)
      (_: if config.services.pipewire.enable then null else "PipeWire is not enabled"))

    (lib.mkIf (cfg.enable || wanted.services ? pipewire) {
      # Without rtkit the audio threads lose realtime scheduling under load.
      security.rtkit.enable = true;

      services.pipewire = {
        enable = true;
        alsa.enable = true;
        pulse.enable = true;
        wireplumber.enable = true;
      };
    })
  ];
}
