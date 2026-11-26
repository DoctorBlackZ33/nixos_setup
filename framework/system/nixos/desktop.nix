# A headless host leaves graphical wants unmet instead of enabling graphics.
{ config, lib, pkgs, framework, facts, ... }:
let
  inherit (config.sysMod) wanted;
  inherit (framework.capabilities) checkWants;
  cfg = config.sysMod.desktop;

  wants = kind: name: cfg.enable && builtins.hasAttr name wanted.${kind};

  compositor = wants "services" "hyprland" || wants "services" "niri";

  compositors = {
    hyprland = config.programs.hyprland.enable;
    niri = config.programs.niri.enable;
  };

  portalPackages = {
    hyprland = config.programs.hyprland.portalPackage;
    gtk = pkgs.xdg-desktop-portal-gtk;
    gnome = pkgs.xdg-desktop-portal-gnome;
  };
  wantedPortals = lib.filter (wants "portals") (lib.attrNames portalPackages);
  installed = name: lib.elem portalPackages.${name} config.xdg.portal.extraPortals;
  installedWantedPortals = lib.filter installed wantedPortals;

  # Only a backend that is installed may be the default.
  fallback = if lib.elem "gtk" installedWantedPortals then [ "gtk" ] else lib.take 1 installedWantedPortals;
in
{
  options.sysMod.desktop.enable = lib.mkOption {
    type = lib.types.bool;
    default = facts.kind == "workstation";
    defaultText = lib.literalExpression "true on workstations";
    description = "Whether this host offers a graphical session (compositor, portals) when one is requested.";
  };

  config = lib.mkMerge [
    (checkWants facts.name "services" (removeAttrs wanted.services [ "pipewire" ]) (name:
      if !(compositors ? ${name}) then "that service is unsupported"
      else if !compositors.${name} then "the compositor is not enabled"
      else null))

    (checkWants facts.name "portals" wanted.portals (name:
      if !(portalPackages ? ${name}) then "that portal backend is unsupported"
      else if !config.xdg.portal.enable || !installed name
      then "the portal backend is not enabled"
      else null))

    (lib.mkIf (wants "services" "hyprland") {
      programs.hyprland = {
        enable = true;
        xwayland.enable = true;
      };
    })

    (lib.mkIf (wants "services" "niri") {
      programs.niri.enable = true;
    })

    (lib.mkIf compositor {
      hardware.graphics.enable = true;

      # A session without fonts renders boxes. Which fonts is the host's
      # choice; this is only nixpkgs' own baseline.
      fonts.enableDefaultPackages = lib.mkDefault true;
    })

    (lib.mkIf (wantedPortals != [ ]) {
      xdg.portal.extraPortals = map (name: portalPackages.${name}) wantedPortals;
    })

    (lib.mkIf (installedWantedPortals != [ ]) {
      xdg.portal = {
        enable = true;
        config = lib.mkMerge [
          { common.default = fallback; }
          # The gtk portal cannot capture the screen on Hyprland.
          (lib.mkIf (lib.elem "hyprland" installedWantedPortals) {
            hyprland = {
              default = fallback;
              "org.freedesktop.impl.portal.ScreenCast" = [ "hyprland" ];
              "org.freedesktop.impl.portal.Screenshot" = [ "hyprland" ];
            };
          })
        ];
      };
    })
  ];
}
