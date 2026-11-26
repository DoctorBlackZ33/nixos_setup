{
  hostName = "srv-2";
  platform = "x86_64-linux";
  managed = "nixos";
  kind = "server";
  location = "rack-1";
  gpu.vulkan = false;
  extra.emptyString = "";
}
