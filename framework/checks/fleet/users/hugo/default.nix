# Wants the secret gina asks for, but group-readable.
{ ... }:
{
  homeMod.requires.secrets.shared = {
    required = false;
    mode = "0440";
  };
}
