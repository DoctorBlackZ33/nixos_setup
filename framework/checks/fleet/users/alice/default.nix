# A desktop user who gates her graphical session on the host kind.
{ lib, facts, ... }:
{
  config = lib.mkMerge [
    {
      homeMod.fish.enable = true;
      homeMod.fish.aliases.ll = "ls -lah";
      homeMod.git.enable = true;
      homeMod.git.settings.user.name = "Alice";
      environment.sessionVariables.EDITOR = "vi";
    }

    (lib.mkIf (facts.kind == "workstation") {
      homeMod.hyprland.enable = true;
      homeMod.hyprland.settings.general.gaps_in = 5;
      homeMod.hyprland.fragments = [ ./session.lua ];
      homeMod.hyprland.startupCommands = [ "quickshell --config alice" ];
      homeMod.quickshell.enable = true;
      homeMod.quickshell.activeConfig = "alice";
      homeMod.fuzzel.enable = true;
      homeMod.mako.enable = true;
    })
  ];
}
