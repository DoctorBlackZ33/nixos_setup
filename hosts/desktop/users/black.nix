# What black's session looks like on this host only.
{ lib, ... }:
{
  homeMod.hyprland.floatingToggleChord = "SUPER + SPACE";
  homeMod.hyprland.fragments = lib.mkAfter [ ../../common/hypr-vm.lua ];

  homeMod.quickshell.clockPrecision = "Seconds";
  homeMod.quickshell.clockFormat = "yyyy-MM-dd HH:mm:ss";
  homeMod.quickshell.label = "desktop";
}
