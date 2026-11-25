# A command-line user with no graphical needs.
{ ... }:
{
  homeMod.fish.enable = true;
  homeMod.git.enable = true;
  homeMod.gh.enable = true;
  homeMod.direnv.enable = true;
  homeMod.direnv.settings.global.warn_timeout = "30s";
  homeMod.yazi.enable = true;
  homeMod.zoxide.enable = true;
}
