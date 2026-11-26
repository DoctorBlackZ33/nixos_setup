# Most checks decide their named conditions during evaluation. Manifest
# parity and fixture secret decryption also check realized store outputs.
{ pkgs, system, inputs }:
let
  inherit (pkgs) lib;

  framework = import ../lib { inherit lib; };
  inherit (framework) sections;

  mkCheck = framework.mkCheck pkgs;

  fails = value: !(builtins.tryEval (builtins.deepSeq value value)).success;
  evaluates = derivation: builtins.isString derivation.drvPath;
  diagnoses = needles: lib.any (message: lib.all (needle: lib.hasInfix needle message) needles);
  wantedDiagnostic = host: kind: name: sources:
    diagnoses ([ "host '${host}'" "${kind} '${name}'" ] ++ map (user: "user ${user}") sources);
  wantedKinds = lib.attrNames framework.capabilities.kinds ++ [ "facts" ];
  emptyKinds = lib.genAttrs wantedKinds (_: { });

  # --- fixtures -----------------------------------------------------------
  hostFacts = {
    hostName = "fixture";
    platform = system;
    managed = "standalone";
    kind = "workstation";
    gpu.vendor = "amd";
  };

  facts = framework.facts.resolve {
    name = "fixture";
    facts = hostFacts;
  };

  # --- facts --------------------------------------------------------------
  detected = framework.facts.fromFacter {
    system = "aarch64-linux";
    virtualisation = "kvm";
    hardware = {
      graphics_card = [
        { vendor.value = 32902; }
        { vendor.value = 4318; }
      ];
      monitor = [
        {
          detail = {
            width = 2560;
            height = 1440;
          };
          resources = [
            {
              type = "monitor";
              width = 2560;
              height = 1440;
              vertical_frequency = 144;
            }
          ];
        }
      ];
    };
  };

  layered = framework.facts.resolve {
    name = "layered";
    facts = {
      hostName = "layered";
      managed = "standalone";
      kind = "server";
      gpu.vendor = "amd";
    };
    report = {
      system = "x86_64-linux";
      virtualisation = "none";
      hardware.graphics_card = [ { vendor.value = 6900; } ];
    };
  };

  # --- user layer ---------------------------------------------------------
  inherit (inputs.self) modules;
  standalone = import ../standalone.nix { inherit lib framework inputs; };
  evalHomeWith = moduleArgs: homeModules: standalone {
    inherit pkgs facts homeModules;
    modules = modules.hjem;
    user = "fixture";
    home = "/home/fixture";
    inherit moduleArgs;
  };
  evalHome = evalHomeWith { };
  wantsOf = wants: (evalHome [{ homeMod = { inherit wants; }; }]).wants;

  filesOf = profile: profile.configuration.manifest.files;
  fileAt = target: files: lib.findFirst (file: file.target == target) null files;
  configFile = profile: path: fileAt "/home/fixture/.config/${path}" (filesOf profile);
  storeSources = profile: lib.all
    (file: lib.hasPrefix "${builtins.storeDir}/" "${file.source}") (filesOf profile);
  programModules = lib.remove "core" (lib.attrNames modules.hjem);

  hyprland = evalHome [
    {
      homeMod.hyprland = {
        enable = true;
        settings.general.gaps_in = 5;
        fragments = [ ./fragment.lua ];
        startupCommands = [ "quickshell --config check" ];
        floatingToggleChord = "SUPER + SPACE";
      };
    }
  ];
  hyprlandLua = (configFile hyprland "hypr/hyprland.lua").source.text;

  overridden = evalHome [
    {
      homeMod.hyprland.enable = true;
      homeMod.hyprland.sections.policy = lib.mkForce {
        order = sections.order.early;
        text = "-- replaced";
      };
    }
  ];

  shell = evalHome [
    {
      environment.sessionVariables.EDITOR = "nvim";
      homeMod = {
        fish.enable = true;
        fish.aliases.ll = "ls -lah";
        git.enable = true;
        gh.enable = true;
        direnv.enable = true;
        yazi.enable = true;
        yazi.settings.mgr.show_hidden = true;
        zoxide.enable = true;
      };
    }
  ];
  fishConfig = (configFile shell "fish/config.fish").source.text;

  # Sections as modules define them: through the option type.
  typedSections = definitions:
    (lib.evalModules {
      modules = [
        { options.sections = sections.option "fixture"; }
        { sections = definitions; }
      ];
    }).config.sections;

  bar = evalHome [
    {
      homeMod.quickshell = {
        enable = true;
        activeConfig = "check";
        clockPrecision = "Seconds";
        label = "check";
      };
    }
  ];

  nativeFiles = evalHome [{
    files."home".text = "home";
    files.subdirectory.type = "directory";
    files."skipped".enable = false;
    xdg.cache.files."cache".text = "cache";
    xdg.config.files."config".text = "config";
    xdg.data.files."data".source = ./fleet/hosts/common;
    xdg.state.files."state".text = "state";
    environment.sessionVariables = {
      SECOND = [ "one" "two" ];
      FIRST = "a b";
    };
  }];
  disabledHome = evalHome [{
    enable = false;
    assertions = [{ assertion = false; message = "an inactive profile must not be checked"; }];
    files."ignored".text = "ignored";
    packages = [ pkgs.hello ];
    homeMod.wants.services.hyprland = { };
  }];

  # --- synthetic fleet ----------------------------------------------------
  inventory = import ./fleet/deployments.nix;

  secrets = {
    directory = ./fleet/secrets;
    # Public half of a throwaway master key; see fleet/secrets/README.md.
    extraEncryptionPubkeys = [ "age173w2sh800fn48f3mz0grpp95sagfm7fh77rzl9gssw7lcm28eg9qwpe9ut" ];
  };

  buildFleet = { deployments, ... }@args: import ../lib/fleet.nix ({
    inherit lib framework inputs modules secrets;
    root = ./fleet;
  } // args // {
    deployments = framework.inventory.eval deployments;
  });
  fleetOf = deployments: buildFleet { inherit deployments; };

  # Exercise the root flake's framework module, including overrides of systems.
  configFlake = settings: modules: inputs.flake-parts.lib.mkFlake { inherit inputs; } {
    imports = [ inputs.flake-parts.flakeModules.modules ../flake-module.nix ] ++ modules;
    framework = {
      root = ./fleet;
      frameworkChecks = false;
    } // settings;
  };

  fleet = fleetOf inventory.valid;
  specialized = lib.mapAttrs (host: deployment:
    (fleetOf { ${host} = deployment; }).nixosConfigurations.${host}) inventory.specialized;
  rejected = name: fleetOf { ${name} = inventory.invalid.${name}; };
  rejectedNixos = name: (rejected name).nixosConfigurations.${name}.config;
  edge = name: fleetOf { ${name} = inventory.edge.${name}; };
  disabledUser = (edge "disabled-user").nixosConfigurations.disabled-user.config;
  disabledStandalone = edge "disabled-standalone";
  withSecrets = backend: deployments: buildFleet {
    secrets = backend;
    inherit deployments;
  };
  secretHost = backend: (withSecrets backend { sec-1 = inventory.valid.sec-1; }).nixosConfigurations.sec-1.config;
  withoutCiphertext = secrets // { directory = ./fleet/users; };

  extend = configuration: module: (configuration.extendModules { modules = [ module ]; }).config;
  ws-1 = fleet.nixosConfigurations.ws-1;
  srv-2 = specialized.srv-2;
  tokenConflict = extend (rejected "shared-secret").nixosConfigurations.shared-secret {
    hjem.users.dana.homeMod.wants.secrets.demo-token.mode = lib.mkForce "0440";
  };
  optionalSecretHost = backend:
    (withSecrets backend { sec-1.users = [ "dana" ]; }).nixosConfigurations.sec-1.config;
  missingFacts = extend srv-2 {
    hjem.users.bob.homeMod.wants.facts = {
      "gpu.vulkan" = { }; # false
      "extra.emptyString" = { };
      displays = { }; # []
      "extra.absent" = { };
      virtualisation.required = false; # null
      extra.required = false; # nonempty with an empty-valued member; available
      location = { }; # a nonempty string is available
    };
  };
  emptyFactSet = extend ws-1 {
    hjem.users.alice.homeMod.wants.facts.extra = { };
  };
  unsupported = extend ws-1 {
    hjem.users.alice.homeMod.wants = {
      services.cups = { };
      services.pulseaudio.required = false;
      portals.kde = { };
      portals.kwallet.required = false;
    };
  };
  disabledProviders = extend ws-1 {
    programs.hyprland.enable = lib.mkForce false;
    services.pipewire.enable = lib.mkForce false;
    security.pam.services.hyprlock.enable = false;
    xdg.portal.extraPortals = lib.mkForce [ ];
  };
  noOptionalPortal = extend ws-1 {
    hjem.users.alice.homeMod = {
      hyprland.enable = lib.mkForce false;
      wants.portals.gtk.required = false;
    };
    xdg.portal.extraPortals = lib.mkForce [ ];
  };
  optionalPortalFallback = extend ws-1 {
    hjem.users.alice.homeMod.wants.portals.gtk.required = false;
    xdg.portal.extraPortals = lib.mkForce [ ws-1.config.programs.hyprland.portalPackage ];
  };

  # frank's configuration needs an argument only `moduleArgs` supplies.
  withArgs = buildFleet {
    moduleArgs.greeting = "hello";
    deployments = {
      srv-1.users = [ "frank" ];
      sa-ws.users = [ "frank" ];
    };
  };

  nixosSystems = fleet.nixosConfigurations // specialized;
  nixos = name: nixosSystems.${name}.config;
  home = name: fleet.hjemConfigurations.${name};
  aliceStandalone = home "alice@sa-ws";
  relocatedHome = (fleetOf {
    sa-ws = { users = [ "bob" ]; homes.bob = "/srv/home/bob"; };
  }).hjemConfigurations."bob@sa-ws";
  hjemUser = host: user: (nixos host).hjem.users.${user};
  userConfigFiles = host: user: (hjemUser host user).xdg.config.files;
  systemPackages = name: map lib.getName (nixos name).environment.systemPackages;
  failing = config: map (assertion: assertion.message) (lib.filter (assertion: !assertion.assertion) config.assertions);

  pipewireActive = cfg: with cfg.services.pipewire;
    enable && alsa.enable && pulse.enable && wireplumber.enable && cfg.security.rtkit.enable;
  workstationPortals =
    let
      inherit (ws-1.config.xdg.portal) enable extraPortals;
      inherit (ws-1.pkgs) xdg-desktop-portal-hyprland xdg-desktop-portal-gtk;
    in
    enable && lib.all (portal: lib.elem (toString portal) (map toString extraPortals)) [
      xdg-desktop-portal-hyprland
      xdg-desktop-portal-gtk
    ];
  providerChecks = {
    services =
      ws-1.config.programs.hyprland.enable
      && ws-1.config.hardware.graphics.enable
      && !ws-1.config.sysMod.audio.enable
      && pipewireActive ws-1.config
      && pipewireActive (nixos "ws-3");
    portals = workstationPortals;
    pam =
      ws-1.config.security.pam.services.hyprlock.name == "hyprlock"
      && ws-1.config.environment.etc."pam.d/hyprlock".source != null;
    secrets =
      let secret = (nixos "sec-1").age.secrets.demo-token;
      in secret.owner == "dave" && secret.mode == "0400" && secret.path == "/run/agenix/demo-token";
  };

  serverWithDesktopUser = (rejected "nixos-server").nixosConfigurations.nixos-server;
  escapedNixos = extend srv-2 { hjem.users.bob.files."../outside".text = "x"; };
  escapedXdgNixos = extend srv-2 {
    hjem.users.bob.xdg.config = {
      directory = "/home/bob/../escape";
      files.probe.text = "x";
    };
  };

  # --- accounts -----------------------------------------------------------
  nixosHosts = lib.attrNames nixosSystems;
  deployedOn = host: ((inventory.valid // inventory.specialized).${host}).users or [ ];
  fixtureUsers = lib.attrNames (builtins.readDir ./fleet/users);
  accountFile = user: import (./fleet/users + "/${user}/account.nix");

  # A user's login account on a host of the valid fleet, `{ }` without one,
  # so a missing account fails a condition instead of the evaluation.
  login = host: user: (nixos host).users.users.${user} or { };
  identity = host: user: {
    uid = (login host user).uid or null;
    description = (login host user).description or null;
    shell = framework.accounts.shellIdentity ((login host user).shell or "none");
  };
  keys = host: user: (login host user).openssh.authorizedKeys.keys or [ ];
  logins = host: lib.attrNames (lib.filterAttrs
    (user: account: lib.elem user fixtureUsers && account.isNormalUser)
    (nixos host).users.users);

  # The deployment is refused with a message naming the file and the field.
  refused = name: file: field: lib.any
    (message: lib.hasInfix file message && lib.hasInfix "`${field}`" message)
    ((rejected name).problems.${name} or [ ]);

  # --- package policy -----------------------------------------------------
  # ivan installs what the package policy makes available: a package only an
  # overlay defines, and one gated on nixpkgs config. Use the same hosts
  # with and without a policy, one per delivery path.
  ivanEverywhere = {
    srv-1.users = [ "ivan" ];
    sa-ws.users = [ "ivan" ];
  };
  withPolicy = buildFleet {
    overlays = [ (final: _: { fleetMarker = final.writeShellScriptBin "fleet-marker" "echo fleet-marker"; }) ];
    nixpkgsConfig.allowUnfree = true;
    deployments = ivanEverywhere;
  };
  withoutPolicy = fleetOf ivanEverywhere;

  installedBy = fleet: {
    nixos = map lib.getName fleet.nixosConfigurations.srv-1.config.users.users.ivan.packages;
    standalone = map lib.getName fleet.hjemConfigurations."ivan@sa-ws".packages;
  };
  followsPolicy = names: lib.elem "fleet-marker" names && lib.elem "cowsay" names;
in
{
  flake-inventory = mkCheck "flake-inventory" {
    "an empty inventory is rejected even without check platforms" =
      fails (lib.attrNames (configFlake { deployments = { }; } [ { systems = lib.mkForce [ ]; } ]));
    "a nonempty inventory cannot erase its check platforms" =
      fails (lib.attrNames (configFlake { deployments.srv-1 = { }; } [ { systems = lib.mkForce [ ]; } ]));
    "a different architecture cannot replace a deployment's check platform" =
      fails (lib.attrNames (configFlake { deployments.srv-1 = { }; } [
        { systems = lib.mkForce [ "aarch64-linux" ]; }
      ]));
    "a nonempty inventory exports its hosts" =
      lib.attrNames (configFlake { deployments.srv-1 = { }; } [ ]).nixosConfigurations == [ "srv-1" ];
    "additional check platforms are allowed" =
      lib.attrNames (configFlake { deployments.srv-1 = { }; } [
        { systems = lib.mkForce [ "x86_64-linux" "aarch64-linux" ]; }
      ]).nixosConfigurations == [ "srv-1" ];
    "a standalone host without users keeps its platform" =
      lib.attrNames (configFlake { deployments.sa-ws = { }; } [ ]).checks == [ "x86_64-linux" ];
  };

  wants-merge = let
    shared = rejectedNixos "shared-secret";
    requiredFacts = [ "gpu.vulkan" "extra.emptyString" "displays" "extra.absent" ];
  in mkCheck "wants-merge" {
    "equal secret modes merge, keeping both users and the required flag" =
      shared.sysMod.wanted.secrets.demo-token == {
        sources = [ "user dana" "user dave" ];
        parameters = { required = true; mode = "0400"; };
      };
    "different typed modes conflict during the NixOS merge" =
      tokenConflict.hjem.users.dana.homeMod.wants.secrets.demo-token.mode == "0440"
      && tokenConflict.hjem.users.dave.homeMod.wants.secrets.demo-token.mode == "0400"
      && fails tokenConflict.sysMod.wanted.secrets.demo-token;
    "the system also refuses the conflicting deployment" = fails tokenConflict.system.build.toplevel.drvPath;
    "all kinds exist when no users are deployed" = (nixos "srv-1").sysMod.wanted == emptyKinds;
    "disabled Hjem users contribute nothing" = disabledUser.sysMod.wanted == emptyKinds;
    "a fact that exists is merged with its source without a provider" =
      ws-1.config.sysMod.wanted.facts."gpu.vendor" == {
        sources = [ "user alice" ];
        parameters.required = true;
      }
      && !wantedDiagnostic "ws-1" "fact" "gpu.vendor" [ "alice" ] (failing ws-1.config);
    "false, empty strings, empty lists and unknown paths fail required facts" =
      lib.all (name: wantedDiagnostic "srv-2" "fact" name [ "bob" ] (failing missingFacts)) requiredFacts;
    "empty attribute sets also fail required facts" =
      wantedDiagnostic "ws-1" "fact" "extra" [ "alice" ] (failing emptyFactSet);
    "a null optional fact warns without becoming an assertion" =
      wantedDiagnostic "srv-2" "fact" "virtualisation" [ "bob" ] missingFacts.warnings
      && !wantedDiagnostic "srv-2" "fact" "virtualisation" [ "bob" ] (failing missingFacts);
    "a known nonempty string and set count as available" =
      !wantedDiagnostic "srv-2" "fact" "location" [ "bob" ] (failing missingFacts)
      && !wantedDiagnostic "srv-2" "fact" "extra" [ "bob" ] missingFacts.warnings;
  };

  every-kind-has-provider = mkCheck "every-kind-has-provider" ({
    "coverage matches the declared capability kinds" =
      lib.attrNames providerChecks == lib.attrNames framework.capabilities.kinds;
  } // lib.mapAttrs' (kind: active: lib.nameValuePair "${kind}: wanted system options are active" active) providerChecks);

  contract-types = mkCheck "contract-types" {
    "wants default to required" = (wantsOf { pam.hyprlock = { }; }).pam.hyprlock.required;
    "wants can be optional" = !(wantsOf { portals.gtk.required = false; }).portals.gtk.required;
    "secrets default to owner-only" = (wantsOf { secrets.token = { }; }).secrets.token.mode == "0400";
    "an enabled user without wants has every kind" = wantsOf { } == emptyKinds;
    "a bad secret mode is rejected" = fails (wantsOf { secrets.token.mode = "rw"; });
    "an unknown capability kind is rejected" = fails (wantsOf { service.cups = { }; });
    "an unknown typed parameter is rejected" = fails (wantsOf { services.pipewire.extra = true; });
  };

  facts = mkCheck "facts" {
    "unknown facts are null, not guesses" = facts.location == null && facts.gpu.vulkan == null && facts.virtualisation == null;
    "the inventory key is a fact" = facts.name == "fixture";
    "an unknown kind is rejected" = fails (framework.facts.resolve {
      name = "bad";
      facts = hostFacts // { kind = "desktop"; };
    });
    "a host without a kind is rejected" = fails (framework.facts.resolve {
      name = "bad";
      facts = removeAttrs hostFacts [ "kind" ];
    });
    "an unsupported management mode is rejected" = fails (framework.facts.resolve {
      name = "bad";
      facts = hostFacts // { managed = "unsupported"; };
    });
    "report: platform" = detected.platform == "aarch64-linux";
    "report: hypervisor" = detected.virtualisation == "kvm";
    "report: the discrete card decides" = detected.gpu.vendor == "nvidia";
    "report: preferred mode with refresh" = detected.displays == [
      {
        width = 2560;
        height = 1440;
        refresh = 144;
      }
    ];
    "an unmeasured refresh rate stays unknown" =
      (framework.facts.resolve {
        name = "fixture";
        facts = hostFacts // { displays = [ { width = 1920; height = 1080; } ]; };
      }).displays == [ { width = 1920; height = 1080; refresh = null; } ];
    "report: an empty report claims nothing" = framework.facts.fromFacter { } == {
      gpu = { };
      displays = [ ];
    };
    "detected facts fill gaps" = layered.platform == "x86_64-linux";
    "bare metal has no hypervisor" = layered.virtualisation == null;
    "hand-written facts win" = layered.gpu.vendor == "amd";
  };

  sections = mkCheck "sections" {
    "order first, then name" =
      sections.render {
        sections = typedSections {
          b.text = "B";
          a.text = "A";
          z = { order = sections.order.early; text = "Z"; };
        };
      } == "Z\n\nA\n\nB";
    "headers are optional" =
      sections.render {
        comment = "#";
        sections = typedSections { only.text = "x"; };
      } == "# SECTION: only\nx";
    "a section can be disabled by name" =
      sections.render {
        sections = typedSections {
          kept.text = "kept";
          dropped = { enable = false; text = "dropped"; };
        };
      } == "kept";
  };

  home-hyprland = mkCheck "home-hyprland" {
    "settings are rendered as Lua" = lib.hasInfix "[\"gaps_in\"] = 5" hyprlandLua;
    "fragments are inlined" = lib.hasInfix "fragment inlined by the hyprland check" hyprlandLua;
    "sections keep their order" =
      builtins.match ".*SECTION: settings.*SECTION: sources.*SECTION: policy.*SECTION: startup.*" hyprlandLua != null;
    "the chord is a value" = lib.hasInfix "hl.bind(\"SUPER + SPACE\"" hyprlandLua;
    "startup commands are emitted" = lib.hasInfix "quickshell --config check" hyprlandLua;
    "a section can be replaced by name" =
      lib.hasPrefix "-- SECTION: policy\n-- replaced" (configFile overridden "hypr/hyprland.lua").source.text;
    "it wants the compositor" = hyprland.wants.services ? hyprland;
    "it wants its portals" = hyprland.wants.portals ? hyprland && hyprland.wants.portals ? gtk;
    "it wants a GPU" = hyprland.wants.facts ? "gpu.vendor";
    "it installs no compositor package" = hyprland.configuration.packages == [ ];
  };

  home-shell = mkCheck "home-shell" {
    "aliases" = lib.hasInfix "alias ll 'ls -lah'" fishConfig;
    "environment reaches fish" = lib.hasInfix "set -gx EDITOR 'nvim'" fishConfig;
    "integrations follow settings, direnv last" =
      builtins.match ".*SECTION: settings.*SECTION: environment.*SECTION: yazi.*SECTION: zoxide.*SECTION: direnv.*" fishConfig != null;
    "gh becomes the git credential helper" =
      lib.hasInfix "/bin/gh auth git-credential" (configFile shell "git/config").source.text;
    "settings become a generated file" = configFile shell "yazi/yazi.toml" != null;
    "no settings, no file" = configFile (evalHome [ { homeMod.yazi.enable = true; } ]) "yazi/yazi.toml" == null;
    "files are relative to the XDG config directory" =
      lib.all (file: lib.hasPrefix "/home/fixture/.config/" file.target) (filesOf shell);
    "every file has a store source without evaluation-time builds" = storeSources shell;
    "home-relative file targets cannot escape" =
      fails (evalHome [ { files."../outside".text = "x"; } ]).configuration.manifest.version
      && fails (evalHome [ { files."/etc/outside".text = "x"; } ]).configuration.manifest.version
      && fails escapedNixos.system.build.toplevel.drvPath;
    "traversal in an XDG root cannot hide from the target check" =
      fails (evalHome [{
        xdg.config.directory = "/home/fixture/../escape";
        xdg.config.files.probe.text = "x";
      }]).configuration.manifest.version
      && fails escapedXdgNixos.system.build.toplevel.drvPath;
    "a file with both text and source is rejected" =
      fails (builtins.toJSON (filesOf (evalHome [ { files."both" = { text = "x"; source = ./default.nix; }; } ])));
    "without a secrets backend there is no secret path" =
      fails (builtins.toJSON (filesOf (evalHome [
        ({ config, ... }: { files."token".text = config.homeMod.secretPath "token"; })
      ])));
    "a misspelled option is rejected" = fails (evalHome [
      {
        homeMod.fish.enable = true;
        homeMod.fish.alaises.ll = "ls";
      }
    ]).configuration.manifest.version;
  };

  home-quickshell = mkCheck "home-quickshell" {
    "policy is generated" =
      lib.hasInfix "clockPrecision: SystemClock.Seconds" (configFile bar "quickshell/check/DesktopPolicy.qml").source.text;
    "the label is quoted" =
      lib.hasInfix "label: \"check\"" (configFile bar "quickshell/check/DesktopPolicy.qml").source.text;
    "an invalid precision is rejected" = fails ((configFile (evalHome [
      {
        homeMod.quickshell.enable = true;
        homeMod.quickshell.clockPrecision = "Sometimes";
      }
    ]) "quickshell/default/DesktopPolicy.qml").source.text);
    "it wants nothing from the host" = bar.wants == emptyKinds;
  };

  home-native = mkCheck "home-native" {
    "the files are enabled and ordered like the NixOS manifest" =
      nativeFiles.configuration.manifest.version == 3
      && map (file: file.target) (filesOf nativeFiles) == [
        "/home/fixture/home"
        "/home/fixture/subdirectory"
        "/home/fixture/.cache/cache"
        "/home/fixture/.config/config"
        "/home/fixture/.config/environment.d/60-home.conf"
        "/home/fixture/.local/share/data"
        "/home/fixture/.local/state/state"
      ];
    "a native directory entry needs no source in the manifest or closure" =
      let
        directory = fileAt "/home/fixture/subdirectory" (filesOf nativeFiles);
      in
      directory.type == "directory" && !(directory ? source) && evaluates nativeFiles.closure;
    "standalone environment values are rendered in sorted order" =
      (configFile nativeFiles "environment.d/60-home.conf").source.text == "FIRST=\"a b\"\nSECOND=\"one:two\"\n";
    "only a nonempty environment yields an environment.d file" =
      configFile (evalHome [ ]) "environment.d/60-home.conf" == null;
    "an absolute XDG root outside the home may be set explicitly" =
      let
        profile = evalHome [{
          xdg.config.directory = "/srv/config/fixture";
          xdg.config.files.probe.text = "x";
        }];
        files = filesOf profile;
      in
      map (file: file.target) files == [
        "/srv/config/fixture/environment.d/60-home.conf"
        "/srv/config/fixture/probe"
      ] && (fileAt "/srv/config/fixture/environment.d/60-home.conf" files).source.text
        == "XDG_CONFIG_HOME=\"/srv/config/fixture\"\n";
    "a duplicate target is refused across the home and XDG groups" =
      fails (evalHome [{
        files.".config/conflict".text = "first";
        xdg.config.files."conflict".text = "second";
      }]).configuration.manifest.version;
    "an enabled user's assertions are enforced" =
      fails (evalHome [{
        assertions = [{ assertion = false; message = "fixture assertion"; }];
      }]).configuration.manifest.version;
    "direct standalone calls refuse reserved module arguments" =
      lib.all (name: fails (evalHomeWith { ${name} = null; } [ ]).configuration.manifest.version)
        [ "name" "hjem-lib" "osOptions" "utils" ];
    "a disabled profile delivers no files or packages and asks for nothing" =
      filesOf disabledHome == [ ] && disabledHome.configuration.packages == [ ] && disabledHome.wants == { };
  };
}
// lib.listToAttrs (map
  # Spec section 12: every program module evaluates on its own.
  (name: lib.nameValuePair "home-module-${name}" (mkCheck "home-module-${name}" {
    "enabling only ${name} evaluates" =
      let
        enabled = evalHome [ { homeMod.${name}.enable = true; } ];
      in
      storeSources enabled
      && lib.all evaluates enabled.configuration.packages
      && builtins.deepSeq enabled.wants (lib.attrNames enabled.wants == lib.attrNames emptyKinds);
  }))
  programModules)
// {
  fleet-nixos = mkCheck "fleet-nixos" {
    "a desktop user gets the compositor on a workstation" = (nixos "ws-1").programs.hyprland.enable;
    "her portal backends are installed" = workstationPortals;
    "the compositor want keeps its source and default parameters" =
      ws-1.config.sysMod.wanted.services.hyprland == {
        sources = [ "user alice" ];
        parameters.required = true;
      };
    "the workstation fulfils its users' wants" = failing ws-1.config == [ ];
    "files are delivered through Hjem" =
      lib.hasPrefix builtins.storeDir
        "${(userConfigFiles "ws-1" "alice")."hypr/hyprland.lua".source or ""}";
    "packages are delivered through Hjem" = lib.elem "fish" (map lib.getName (hjemUser "ws-1" "alice").packages);
    "environment is delivered through Hjem" =
      ((hjemUser "ws-1" "alice").environment.sessionVariables.EDITOR or null) == "vi";
    "a host can enable audio without enabling the compositor" =
      pipewireActive (nixos "ws-3") && !(nixos "ws-3").programs.hyprland.enable;
    "a host override reaches the user" =
      lib.hasInfix "SUPER + SPACE" (userConfigFiles "ws-2" "alice")."hypr/hyprland.lua".text;
    "the greeter follows the compositor" =
      lib.hasInfix "start-hyprland" (nixos "ws-2").services.greetd.settings.default_session.command;
    "development tools are opt-in" = lib.elem "gcc-wrapper" (systemPackages "ws-2") && !(lib.elem "gcc-wrapper" (systemPackages "ws-1"));
    "identity comes from facts" = (nixos "ws-1").networking.hostName == "ws-1";
  };

  fleet-servers = mkCheck "fleet-servers" {
    "a server without users evaluates" = evaluates fleet.nixosConfigurations.srv-1.config.system.build.toplevel;
    "Hjem is not instantiated without inventory users" = !(fleet.nixosConfigurations.srv-1.options ? hjem);
    "a server stays headless" =
      !(nixos "srv-2").programs.hyprland.enable && !(nixos "srv-2").hardware.graphics.enable && !(nixos "srv-2").services.pipewire.enable;
    "a server gets no compilers" = !(lib.elem "gcc-wrapper" (systemPackages "srv-2"));
    "a server runs sshd with keys only" =
      (nixos "srv-1").services.openssh.enable && !(nixos "srv-1").services.openssh.settings.PasswordAuthentication;
    "a server uses networkd" = (nixos "srv-1").networking.useNetworkd && !(nixos "srv-1").networking.networkmanager.enable;
    "a workstation uses NetworkManager" = (nixos "ws-1").networking.networkmanager.enable;
    "a gated desktop user is harmless on a server" =
      !(nixos "srv-arm").programs.hyprland.enable && !((userConfigFiles "srv-arm" "alice") ? "hypr/hyprland.lua");
    "another architecture evaluates from here" =
      (nixos "srv-arm").nixpkgs.hostPlatform.system == "aarch64-linux"
      && evaluates fleet.nixosConfigurations.srv-arm.config.system.build.toplevel;
  };

  fleet-refusal = mkCheck "fleet-refusal" {
    "NixOS server: the error names user, want and host" =
      wantedDiagnostic "nixos-server" "service" "hyprland" [ "carol" ] (failing serverWithDesktopUser.config);
    "NixOS server: the system is refused" = fails serverWithDesktopUser.config.system.build.toplevel.drvPath;
    "NixOS server: the want cannot turn graphics on" =
      !serverWithDesktopUser.config.programs.hyprland.enable && !serverWithDesktopUser.config.hardware.graphics.enable;
    "unsupported required service and portal names fail" =
      wantedDiagnostic "ws-1" "service" "cups" [ "alice" ] (failing unsupported)
      && wantedDiagnostic "ws-1" "portal" "kde" [ "alice" ] (failing unsupported);
    "unsupported optional service and portal names only warn" =
      wantedDiagnostic "ws-1" "service" "pulseaudio" [ "alice" ] unsupported.warnings
      && wantedDiagnostic "ws-1" "portal" "kwallet" [ "alice" ] unsupported.warnings
      && !wantedDiagnostic "ws-1" "service" "pulseaudio" [ "alice" ] (failing unsupported)
      && !wantedDiagnostic "ws-1" "portal" "kwallet" [ "alice" ] (failing unsupported);
    "known wants check the final compositor, PipeWire, portal and PAM state" =
      wantedDiagnostic "ws-1" "service" "hyprland" [ "alice" ] (failing disabledProviders)
      && wantedDiagnostic "ws-1" "service" "pipewire" [ "alice" ] (failing disabledProviders)
      && wantedDiagnostic "ws-1" "portal" "hyprland" [ "alice" ] (failing disabledProviders)
      && wantedDiagnostic "ws-1" "PAM service" "hyprlock" [ "alice" ] (failing disabledProviders)
      && !(disabledProviders.environment.etc ? "pam.d/hyprlock");
    "an unavailable optional portal only warns and is never the fallback" =
      !noOptionalPortal.xdg.portal.enable
      && evaluates noOptionalPortal.system.build.toplevel
      && wantedDiagnostic "ws-1" "portal" "gtk" [ "alice" ] noOptionalPortal.warnings
      && optionalPortalFallback.xdg.portal.config.common.default == "hyprland"
      && failing optionalPortalFallback == [ ]
      && wantedDiagnostic "ws-1" "portal" "gtk" [ "alice" ] optionalPortalFallback.warnings;
    "disabled Hjem users do not cause failures or start graphics" =
      failing disabledUser == [ ] && !disabledUser.programs.hyprland.enable;
    "a deployed user without an account is reported as such" =
      diagnoses [ "user 'erin' is deployed here but has no" ] (failing (rejectedNixos "no-account"));
    "disabling Hjem does not waive a deployed user's account" =
      diagnoses [ "user 'erin' is deployed here but has no" ] (failing (rejectedNixos "disabled-no-account"))
      && fails (rejectedNixos "disabled-no-account").system.build.toplevel.drvPath;
    "a host may not contradict its hostname fact" =
      diagnoses [ "hostName fact is \"bad-name\"" ] (failing (rejectedNixos "identity-mismatch"))
      && fails (rejectedNixos "identity-mismatch").system.build.toplevel.drvPath;
    "a host's _module.args cannot override authoritative facts" =
      let cfg = (edge "facts-override").nixosConfigurations.facts-override.config;
      in cfg.networking.hostName == "bad-facts"
        && cfg.networking.useNetworkd && !cfg.networking.networkmanager.enable
        && !cfg.sysMod.desktop.enable && !cfg.programs.hyprland.enable && !cfg.hardware.graphics.enable
        && evaluates cfg.system.build.toplevel;
    "a standalone host refuses a system module" =
      diagnoses [ "hosts/sa-system/default.nix" "standalone" ] (rejected "standalone-system").problems.standalone-system
      && fails (rejected "standalone-system").hjemConfigurations."bob@standalone-system".manifest.version;
  };

  fleet-secrets = mkCheck "fleet-secrets" {
    "a wanted secret is declared for agenix" = (nixos "sec-1").age.secrets ? demo-token;
    "it belongs to the one user who asked" = (nixos "sec-1").age.secrets.demo-token.owner == "dave";
    "it has the requested mode" = (nixos "sec-1").age.secrets.demo-token.mode == "0400";
    "the user layer gets a path, not a value" =
      (userConfigFiles "sec-1" "dave")."demo/env".text == "TOKEN_FILE=/run/agenix/demo-token";
    "the configured secret has the expected recipient and ciphertext" =
      (nixos "sec-1").age.rekey.hostPubkey == (import ./fleet/hosts/sec-1/facts.nix).hostKey
      && toString (nixos "sec-1").age.secrets.demo-token.rekeyFile == toString ./fleet/secrets/demo-token.age;
    "the backend fulfils the want" = failing (nixos "sec-1") == [ ];
    "hosts without secret wants declare no secret" = (nixos "srv-2").age.secrets == { };
    "a required secret without a backend fails with its source" =
      wantedDiagnostic "sec-1" "secret" "demo-token" [ "dave" ] (failing (secretHost null));
    "a required secret without ciphertext fails with its source" =
      wantedDiagnostic "sec-1" "secret" "demo-token" [ "dave" ] (failing (secretHost withoutCiphertext));
    "an optional secret warns whether missing a backend or ciphertext" =
      lib.all (backend:
        let cfg = optionalSecretHost backend;
        in wantedDiagnostic "sec-1" "secret" "demo-token" [ "dana" ] cfg.warnings
          && failing cfg == [ ])
        [ null withoutCiphertext ];
    "a removed agenix declaration follows the want severity despite available ciphertext" =
      let
        required = extend fleet.nixosConfigurations.sec-1 { age.secrets = lib.mkForce { }; };
        optional = extend (withSecrets secrets { sec-1.users = [ "dana" ]; }).nixosConfigurations.sec-1 {
          age.secrets = lib.mkForce { };
        };
      in wantedDiagnostic "sec-1" "secret" "demo-token" [ "dave" ] (failing required)
        && failing optional == [ ]
        && wantedDiagnostic "sec-1" "secret" "demo-token" [ "dana" ] optional.warnings;
    "the runtime secret path may not be overridden" =
      let cfg = extend fleet.nixosConfigurations.sec-1 {
        age.secrets.demo-token.path = "/run/not-the-registered-path";
      };
      in wantedDiagnostic "sec-1" "secret" "demo-token" [ "dave" ] (failing cfg);
    "the single-reader rule includes both users, with or without ciphertext" =
      lib.all (backend:
        let
          cfg = (withSecrets backend { inherit (inventory.invalid) shared-secret; }).nixosConfigurations.shared-secret.config;
        in diagnoses [ "host 'shared-secret'" "secret 'demo-token'" "user dana" "user dave" "exactly one reader" ] (failing cfg))
        [ secrets withoutCiphertext ];
  };

  # The copy `agenix rekey` produced must open with the fixture host's key.
  fleet-secret-decrypts = pkgs.runCommand "check-fleet-secret-decrypts"
    { nativeBuildInputs = [ pkgs.rage ]; }
    ''
      install -m 600 ${./fleet/secrets/fixture-host-key} key
      test "$(rage -d -i key ${(nixos "sec-1").age.secrets.demo-token.file})" = "fixture value, used by no host"
      touch $out
    '';

  standalone-manifest =
    let
      native = hjemUser "ws-1" "alice";
      fileToJson = inputs.hjem.hjem-lib.${pkgs.stdenv.hostPlatform.system}.fileToJson;
      nixosFiles = map fileToJson (lib.filter (file: file.enable) (lib.concatMap lib.attrValues [
        native.files native.xdg.cache.files native.xdg.config.files native.xdg.data.files native.xdg.state.files
      ]));
      environmentTarget = "${native.directory}/.config/environment.d/60-home.conf";
      environment = fileAt environmentTarget aliceStandalone.manifest.files;
      standaloneFiles = lib.filter (file: file.target != environmentTarget) aliceStandalone.manifest.files;
      normalize = files: lib.sort (a: b: a.target < b.target) (map
        (file: (removeAttrs file [ "source" ]) // { target = lib.removePrefix "${native.directory}/" file.target; })
        files);
      wanted = fleet.wants."alice@sa-ws";
      disabled = disabledStandalone.hjemConfigurations."carol@disabled-standalone";
      manifest = pkgs.writeText "standalone-v3.json" (builtins.toJSON aliceStandalone.manifest);
      nixosManifest = pkgs.writeText "nixos-v3.json" (builtins.toJSON nixosFiles);
      conditions = mkCheck "standalone-parity" {
        "both paths deliver the same targets and link metadata" = normalize nixosFiles == normalize standaloneFiles;
        "both paths install the same packages" =
          lib.sort lib.lessThan (map (p: p.outPath) native.packages)
          == lib.sort lib.lessThan (map (p: p.outPath) aliceStandalone.packages);
        "the host override reaches standalone" =
          (fileAt "${native.directory}/.config/demo/host" standaloneFiles).source.text == "fixture workstation";
        "only standalone writes environment.d for the same EDITOR" =
          native.environment.sessionVariables.EDITOR == "vi"
          && fileAt environmentTarget nixosFiles == null
          && environment.source.text == "EDITOR=\"vi\"\n";
        "standalone reports wants without refusing an unsupported service" =
          wanted.services.hyprland.required && wanted.portals.hyprland.required
          && wanted.services.cups.required && aliceStandalone.manifest.version == 3;
        "disabled standalone users export no files, packages or wants" =
          disabled.manifest.files == [ ] && disabled.packages == [ ]
          && disabledStandalone.wants."carol@disabled-standalone" == { };
      };
    in pkgs.runCommand "check-standalone-manifest" {
      nativeBuildInputs = [ pkgs.cue pkgs.jq pkgs.diffutils ];
      inherit manifest nixosManifest;
      parity = conditions.drvPath;
    } ''
      export CUE_CACHE_DIR="$TMPDIR/cue-cache" CUE_CONFIG_DIR="$TMPDIR/cue-config"
      cue vet -c ${inputs.hjem.outPath}/manifest/v3.cue "$manifest"
      jq -r 'sort_by(.target)[] | select(.source != null) | [.target, .source] | @tsv' "$nixosManifest" > old-sources
      jq -r --arg env ${lib.escapeShellArg environmentTarget} \
        '.files | sort_by(.target)[] | select(.target != $env and .source != null) | [.target, .source] | @tsv' "$manifest" > new-sources
      diff -u <(cut -f1 old-sources) <(cut -f1 new-sources)
      while IFS=$'\t' read -r target old_source && IFS=$'\t' read -r _ new_source <&3; do
        if ! diff -qr -- "$old_source" "$new_source"; then echo "source contents differ at $target" >&2; exit 1; fi
      done < old-sources 3< new-sources
      touch "$out"
    '';

  fleet-inventory = mkCheck "fleet-inventory" {
    "four NixOS hosts and only the standalone user are exported" =
      lib.attrNames fleet.nixosConfigurations == [ "sec-1" "srv-1" "srv-arm" "ws-1" ]
      && lib.attrNames fleet.hjemConfigurations == [ "alice@sa-ws" ]
      && lib.attrNames fleet.wants == [ "alice@sa-ws" ];
    "systems come from the facts" = lib.sort lib.lessThan fleet.systems == [ "aarch64-linux" "x86_64-linux" ];
    "every deployable thing has its own check" =
      lib.attrNames (fleet.checksFor "aarch64-linux") == [ "nixos-srv-arm" ]
      && lib.attrNames (fleet.checksFor "x86_64-linux") == [ "home-alice@sa-ws" "nixos-sec-1" "nixos-srv-1" "nixos-ws-1" ];
    "every check derivation evaluates" =
      lib.all (platform: lib.all evaluates (lib.attrValues (fleet.checksFor platform))) fleet.systems;
    "an unknown user is rejected" = fails (fleetOf { ws-1.users = [ "nobody" ]; }).nixosConfigurations.ws-1.config.networking.hostName;
    "an unknown host is rejected" = fails (lib.attrNames (fleetOf { ghost = { }; }).nixosConfigurations);
    "a misspelled inventory field is rejected" = fails (fleetOf { ws-1.user = [ "alice" ]; }).systems;
    "two deployments of one host are rejected" =
      fails (lib.attrNames (fleetOf {
        first.host = "srv-1";
        second.host = "srv-1";
      }).nixosConfigurations);
    "a user listed twice is rejected" =
      fails (fleetOf { ws-1.users = [ "alice" "alice" ]; }).nixosConfigurations.ws-1.config.networking.hostName;
    "a home for an unlisted user is rejected" =
      fails (fleetOf { sa-ws = { users = [ "bob" ]; homes.bbo = "/srv/home/bob"; }; }).hjemConfigurations."bob@sa-ws".manifest.version;
    "a relative home is rejected" =
      fails (fleetOf { sa-ws = { users = [ "bob" ]; homes.bob = "srv/home/bob"; }; }).hjemConfigurations."bob@sa-ws".manifest.version;
    "a home override on a NixOS host is rejected" =
      fails (fleetOf { ws-1 = { users = [ "alice" ]; homes.alice = "/srv/alice"; }; }).nixosConfigurations.ws-1.config.networking.hostName;
    "a standalone home directory may be relocated without losing files or packages" =
      relocatedHome.manifest.files != [ ]
      && lib.all (file: lib.hasPrefix "/srv/home/bob/" file.target) relocatedHome.manifest.files
      && lib.elem "fish" (map lib.getName relocatedHome.packages);
    "moduleArgs reach users inside NixOS" =
      withArgs.nixosConfigurations.srv-1.config.hjem.users.frank.xdg.config.files."demo/greeting".text == "hello";
    "moduleArgs reach standalone users" =
      (fileAt "/home/frank/.config/demo/greeting" withArgs.hjemConfigurations."frank@sa-ws".manifest.files).source.text == "hello";
    "moduleArgs may not shadow framework arguments" =
      lib.all (arg: fails (lib.attrNames (buildFleet {
        moduleArgs.${arg} = { };
        deployments.srv-1 = { };
      }).nixosConfigurations)) [ "facts" "name" "hjem-lib" ];
  };

  fleet-accounts = mkCheck "fleet-accounts" {
    "identity comes from users/<user>/account.nix" =
      lib.all
        (host: lib.all
          (user:
            (login host user).uid or null == (accountFile user).uid
            && (login host user).description or null == (accountFile user).description)
          (deployedOn host))
        nixosHosts;
    "a user is the same account on every host they are deployed to" =
      let
        hosts = lib.filter (host: lib.elem "alice" (deployedOn host)) nixosHosts;
      in
      builtins.length hosts == 3
      && lib.all (host: identity host "alice" == { inherit (accountFile "alice") uid description shell; }) hosts;
    "groups come only from the host" =
      lib.elem "wheel" ((login "ws-2" "alice").extraGroups or [ ])
      && ((login "ws-1" "alice").extraGroups or null) == [ ];
    "user keys and host keys add up" =
      keys "ws-1" "alice" == (accountFile "alice").authorizedKeys
      && lib.all (key: lib.elem key (keys "ws-2" "alice")) (accountFile "alice").authorizedKeys
      && lib.any (lib.hasSuffix " alice-on-ws-2") (keys "ws-2" "alice")
      && !(lib.any (lib.hasSuffix " alice-on-ws-2") (keys "ws-1" "alice"));
    "a host can override a single value" =
      (identity "srv-2" "bob").shell == "bash"
      && (identity "ws-1" "bob").shell == (accountFile "bob").shell
      && (identity "srv-2" "bob").uid == (accountFile "bob").uid;
    "bash in an account file is the interactive bash login shell" =
      identity "srv-2" "lena" == { inherit (accountFile "lena") uid description shell; };
    "a user who is not deployed to a host gets no account there" =
      lib.all (host: lib.subtractLists (deployedOn host) (logins host) == [ ]) nixosHosts;
    "a host keeps accounts of its own" = lib.elem "wheel" ((login "srv-1" "admin").extraGroups or [ ]);
    "groups in an account file are refused" =
      fails (rejectedNixos "account-groups").networking.hostName
      && refused "account-groups" "users/judy/account.nix" "groups";
    "a misspelled account field is refused" =
      fails (rejectedNixos "account-typo").networking.hostName
      && refused "account-typo" "users/kent/account.nix" "descripton";
    "also on a host without a system evaluation" =
      fails (rejected "account-typo-standalone").hjemConfigurations."kent@account-typo-standalone".manifest.version
      && refused "account-typo-standalone" "users/kent/account.nix" "descripton";
    # tryEval proves refusal; the condition names preserve file/field context.
    "NixOS refuses users/mira/account.nix: uid is a string" =
      fails (rejectedNixos "account-uid-nixos").networking.hostName;
    "standalone refuses users/mira/account.nix: uid is a string" =
      fails (rejected "account-uid-standalone").hjemConfigurations."mira@account-uid-standalone".manifest.version;
    "NixOS refuses users/nick/account.nix: description is a list" =
      fails (rejectedNixos "account-description-nixos").networking.hostName;
    "standalone refuses users/nick/account.nix: description is a list" =
      fails (rejected "account-description-standalone").hjemConfigurations."nick@account-description-standalone".manifest.version;
  };

  fleet-packages = mkCheck "fleet-packages" {
    "the overlay reaches the NixOS system's pkgs" = withPolicy.nixosConfigurations.srv-1.pkgs ? fleetMarker;
    "nixpkgs config reaches the NixOS system's pkgs" = withPolicy.nixosConfigurations.srv-1.pkgs.config.allowUnfree;
    "a user inside NixOS installs from them" = followsPolicy (installedBy withPolicy).nixos;
    "a standalone user gets it too" = followsPolicy (installedBy withPolicy).standalone;
    "without a policy the same deployments get neither" =
      !(withoutPolicy.nixosConfigurations.srv-1.pkgs ? fleetMarker)
      && lib.all (names: !(lib.elem "fleet-marker" names) && !(lib.elem "cowsay" names)) (lib.attrValues (installedBy withoutPolicy));
    "nothing leaks into the default fleet" =
      !(fleet.nixosConfigurations.srv-1.pkgs ? fleetMarker)
      && !fleet.nixosConfigurations.srv-1.pkgs.config.allowUnfree;
  };
}
// lib.mapAttrs'
  (name: configuration:
    lib.nameValuePair "fleet-host-${name}" (mkCheck "fleet-host-${name}" {
      "${name} evaluates to a system" = evaluates configuration.config.system.build.toplevel;
    }))
  nixosSystems
