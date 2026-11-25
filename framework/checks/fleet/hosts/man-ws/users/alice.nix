# Host-specific user override on a host without a NixOS evaluation (R7).
{ ... }:
{
  xdg.config.files."demo/host".text = "man-ws";
}
