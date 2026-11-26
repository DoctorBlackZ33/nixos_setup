# Asks for the secret dave already reads.
{ ... }:
{
  homeMod.wants.secrets.demo-token = {
    required = false;
    mode = "0400";
  };
}
