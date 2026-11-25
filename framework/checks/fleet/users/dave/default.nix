# Needs one secret and writes its runtime path, never its value, into a file.
{ config, ... }:
{
  homeMod.requires.secrets.demo-token = { };

  xdg.config.files."demo/env".text = "TOKEN_FILE=${config.homeMod.secretPath "demo-token"}";
}
