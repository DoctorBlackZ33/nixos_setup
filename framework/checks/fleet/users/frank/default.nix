# Uses an argument only the config flake can supply (`framework.moduleArgs`).
{ greeting, ... }:
{
  xdg.config.files."demo/greeting".text = greeting;
}
