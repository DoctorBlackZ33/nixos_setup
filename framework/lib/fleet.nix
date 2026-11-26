# Inventory + config tree -> outputs. `deployments` says which users run on
# which host; `hosts/<host>/facts.nix` says what the host is, and its `managed`
# fact alone selects the adapters:
#
#   nixos           NixOS system, users through Hjem inside it
#   standalone      no system output, users through `hjem standalone`
#
# The root flake and the synthetic fleet in framework/checks both use this
# function.
{ lib
, framework
, inputs
, modules
, root
, deployments
, secrets ? null
, moduleArgs ? { }
, overlays ? [ ]
, nixpkgsConfig ? { }
}:
let
  # Every delivery path starts at the root's nixpkgs input.
  inherit (inputs) nixpkgs;

  hostsDirectory = root + "/hosts";
  usersDirectory = root + "/users";

  directoriesWith = file: directory:
    lib.attrNames (lib.filterAttrs
      (name: type: type == "directory" && builtins.pathExists (directory + "/${name}/${file}"))
      (builtins.readDir directory));

  knownHosts = directoriesWith "facts.nix" hostsDirectory;
  knownUsers = directoriesWith "default.nix" usersDirectory;

  standalone = import ../standalone.nix { inherit lib framework inputs; };

  # NixOS systems and standalone users see the same overlays and nixpkgs
  # config. NixOS takes both as options; standalone imports nixpkgs below.
  packagePolicy = {
    nixpkgs.overlays = overlays;
    nixpkgs.config = nixpkgsConfig;
  };

  pkgsFor = platform:
    if overlays == [ ] && nixpkgsConfig == { } then
      nixpkgs.legacyPackages.${platform}
    else
      import nixpkgs {
        system = platform;
        inherit overlays;
        config = nixpkgsConfig;
      };

  fail = subject: problems:
    throw (lib.concatStringsSep "\n" ([ "${subject}:" ] ++ map (problem: "  - ${problem}") problems));

  # Arguments the framework hands to modules itself; `moduleArgs` may not
  # shadow them.
  shadowedArgs = framework.modules.shadowedArgs moduleArgs;

  mkTarget = name: entry:
    let
      host = if entry.host != null then entry.host else name;
      directory = hostsDirectory + "/${host}";
      systemPath = directory + "/default.nix";
      reportPath = directory + "/facter.json";

      facts =
        if lib.elem host knownHosts then
          framework.facts.resolve {
            inherit name;
            facts = import (directory + "/facts.nix");
            report = if builtins.pathExists reportPath then lib.importJSON reportPath else null;
          }
        else
          fail "deployment '${name}'" [
            "hosts/${host}/facts.nix does not exist (known hosts: ${lib.concatStringsSep ", " knownHosts})"
          ];

      inherit (facts) managed;

      homeNames = lib.attrNames entry.homes;

      # Who a user is comes from their own account file, wherever they go.
      accountFile = user: "users/${user}/account.nix";
      accountData = lib.genAttrs
        (lib.filter (user: builtins.pathExists (root + "/${accountFile user}")) entry.users)
        (user: import (root + "/${accountFile user}"));
      accounts = lib.mapAttrs (user: framework.accounts.evalUser (accountFile user)) accountData;

      problems =
        map
          (user: "users/${user}/default.nix does not exist (known users: ${lib.concatStringsSep ", " knownUsers})")
          (lib.filter (user: !(lib.elem user knownUsers)) (lib.unique entry.users))
        ++ map (user: "user '${user}' is listed more than once")
          (lib.unique (lib.filter (user: lib.count (other: other == user) entry.users > 1) entry.users))
        ++ map (user: "homes.${user} is set, but '${user}' is not one of the users")
          (lib.filter (user: !(lib.elem user entry.users)) homeNames)
        ++ map (user: "homes.${user} = \"${entry.homes.${user}}\" is not an absolute path")
          (lib.filter (user: !(lib.hasPrefix "/" entry.homes.${user})) homeNames)
        ++ lib.optional (managed == "nixos" && entry.homes != { })
          "homes is set, but on a NixOS host the home directory belongs to the account (users.users.<name>.home)"
        ++ lib.optional (managed == "nixos" && !(builtins.pathExists systemPath))
          "hosts/${host}/default.nix is missing, but the host is managed by ${managed}"
        ++ lib.optional (managed == "standalone" && builtins.pathExists systemPath)
          "hosts/${host}/default.nix exists, but a standalone host has no system evaluation that would use it"
        ++ lib.concatLists (lib.mapAttrsToList
          (user: framework.accounts.problems user (accountFile user))
          accountData);

      # Account files are typed for every deployment that lists the user, so a
      # mistake in one does not wait for the first NixOS host to show.
      checked = value:
        if problems == [ ] then builtins.deepSeq accounts value else fail "deployment '${name}'" problems;

      # R7: one override file per user and host, used by every adapter.
      homeModules = user:
        let
          override = directory + "/users/${user}.nix";
        in
        [ (usersDirectory + "/${user}") ] ++ lib.optional (builtins.pathExists override) override;

      # --- NixOS ----------------------------------------------------------
      nixos = nixpkgs.lib.nixosSystem {
        specialArgs = moduleArgs // { inherit facts framework inputs; };
        modules =
          [ ../adapters/nixos.nix ../system/wants.nix ]
          ++ lib.attrValues modules.nixos
          ++ [
            systemPath
            packagePolicy
            { sysMod.accounts = lib.mapAttrs (_: framework.accounts.asHostDefinitions) accountData; }
          ]
          # R1: which modules exist follows from the inventory and from flake
          # settings, never from this evaluation's config.
          ++ lib.optionals (entry.users != [ ]) [
            inputs.hjem.nixosModules.default
            (import ../adapters/hjem-register.nix { modules = modules.hjem; inherit moduleArgs; })
            (import ../adapters/nixos-users.nix { deployedUsers = entry.users; })
            { hjem.users = lib.genAttrs entry.users (user: { imports = homeModules user; }); }
          ]
          ++ lib.optionals (secrets != null) [
            inputs.agenix.nixosModules.default
            inputs.agenix-rekey.nixosModules.default
            ../system/optional/agenix.nix
            { sysMod.secrets = secrets; }
          ];
      };

      # --- Standalone: users are evaluated on their own ------------------
      homes = lib.genAttrs entry.users (user: standalone {
        pkgs = pkgs.${facts.platform};
        inherit facts moduleArgs user;
        modules = modules.hjem;
        homeModules = homeModules user;
        home = entry.homes.${user} or "/home/${user}";
      });
    in
    {
      inherit name facts problems;
      nixos = checked nixos;
      homes = checked homes;
    };

  targets = lib.mapAttrs mkTarget deployments;

  # One package set per platform, shared by every standalone user on it.
  pkgs = lib.genAttrs (lib.unique (lib.mapAttrsToList (_: target: target.facts.platform) targets)) pkgsFor;

  duplicateHostNames =
    lib.attrNames (lib.filterAttrs (_: names: builtins.length names > 1)
      (lib.groupBy (name: targets.${name}.facts.hostName) (lib.attrNames targets)));

  inventoryProblems =
    map (hostName: "host name '${hostName}' is used by more than one deployment") duplicateHostNames
    ++ map (arg: "moduleArgs.${arg} would shadow an argument the framework provides") shadowedArgs;

  guard = value: if inventoryProblems == [ ] then value else fail "inventory" inventoryProblems;

  managedBy = managed: lib.filterAttrs (_: target: target.facts.managed == managed) targets;

  standaloneOutputs = f: guard (lib.concatMapAttrs
    (name: target: lib.mapAttrs'
      (user: home: lib.nameValuePair "${user}@${name}" (f target.facts user home))
      target.homes)
    (managedBy "standalone"));

  standaloneConfiguration = facts: user: home:
    let
      names = lib.concatLists (lib.mapAttrsToList
        (kind: wants: map (name: "${kind}.${name}") (lib.attrNames wants))
        home.wants);
    in
    if names == [ ] then home.configuration else
      lib.warn "host '${facts.name}': user ${user} wants ${lib.concatStringsSep ", " names}; standalone Hjem does not configure the host system"
        home.configuration;
in
{
  systems = lib.unique (lib.mapAttrsToList (_: target: target.facts.platform) targets);

  nixosConfigurations = guard (lib.mapAttrs (_: target: target.nixos) (managedBy "nixos"));

  # `hjem standalone switch --flake . --flake-attr 'hjemConfigurations."<user>@<name>"'`
  hjemConfigurations = standaloneOutputs standaloneConfiguration;

  # Standalone wants are data for the operator, not checked against the distro.
  wants = standaloneOutputs (_: _: home: home.wants);

  # Every deployment's mistakes as data, `<name> = [ message ]`: the messages
  # its outputs throw, for checks.
  problems = lib.mapAttrs (_: target: target.problems) targets;

  # One check per deployable thing, so a failure names its host and CI can
  # build them independently. NixOS checks are the system toplevels.
  checksFor = system:
    guard (lib.concatMapAttrs
      (name: target:
        if target.facts.managed == "nixos" then
          { "nixos-${name}" = target.nixos.config.system.build.toplevel; }
        else
          lib.mapAttrs'
            (user: home: lib.nameValuePair "home-${user}@${name}" (builtins.seq home.configuration home.closure))
            target.homes)
      (lib.filterAttrs (_: target: target.facts.platform == system) targets));
}
