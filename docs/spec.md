# NixOS infrastructure architecture: spec

Status: one flake, native Hjem and user wants. This file is updated with the
code it describes. Section 16 and `AUDIT.md` record earlier versions and
repairs.

Principle: **Mod is general, Conf is specific.** General modules live under
`framework/`; specific values live in the inventory, host and user directories.
Users declare typed wants; NixOS merges and fulfils them through ordinary
system options. The root flake builds NixOS systems and Hjem standalone
homes. Standalone exposes wants for the operator, not system configuration.

Three corollaries that v2 left implicit:

1. **Adapters translate, providers fulfil.** An adapter never knows a capability by name.
2. **The inventory is data.** How outputs are built is framework code; `deployments.nix` only says who runs where.
3. **What a host is selects how it is built.** The `managed` fact picks the adapters; nothing repeats that choice.

---

## 1. Goals

1. Write all config as pure Nix with as few NixOS-class dependencies as possible.
2. Keep user space (home) and root space (system) apart. The interface is resolved host facts, typed user wants and the optional runtime location of secrets (sections 6–7).
3. The user layer must work on NixOS and, without changes, on non-NixOS hosts.
4. The repo grows into a multi-host, mostly-server infrastructure repo: 10+ machines, workstations and servers, NixOS and non-NixOS, several architectures.
5. Secrets use agenix + agenix-rekey, with a hardware key and 1Password (section 11).
6. **Any host evaluates on any machine.** No module needs a build during evaluation (R9), so an x86_64 laptop can check an aarch64 server.
7. **Adding a host touches `hosts/<host>/` and one line of `deployments.nix`.** No check, list or adapter is edited by hand, and no account is written again: a user brings their own (section 10.2).

## 2. Non-goals (for now)

- One flake per program or per feature.
- Installing packages through distro package managers, pip or npm. Packages here are Nix derivations (R5). The distribution or operator remains responsible for standalone system capabilities.
- A nixpkgs per host or per deployment. Every host follows one channel; newer software comes in as single packages (section 4, Q7).
- Configuring the system layer of non-NixOS hosts.
- Adopting clan now (section 10.4).
- A Kubernetes / GPU-cluster abstraction.
- Our own DAG engine or settings-merging engine (section 9).
- A generic contract framework in the style of RFC 189. We keep one table of capability kinds and plain provider modules; there is no registry of supplied capabilities.
- macOS. Nothing here prevents it, nothing here supports it.

## 3. Backbone: what each tool does here

| Tool | Role in this repo | Limits (verified 2026-11-15) |
|---|---|---|
| Flakes | Pinned inputs; outputs per deployment | One root flake and lock cover both deployments and framework checks |
| nixpkgs | One release branch (`nixos-26.05`) for every host and user; individual newer packages from `nixpkgs-unstable` as `pkgs.unstable.<name>` | A branch reference moves only when `nix flake update` runs |
| flake-parts | Structure; the framework ships a flake module that turns inventory + tree into outputs | `perSystem` is for packages and checks. Which nixpkgs platform a host uses follows `facts.platform` |
| Hjem | Writes each user's files and packages. NixOS module for hosts we manage; `hjem standalone switch` everywhere else | The standalone configuration is a version 3 file manifest plus packages. It has no native field for session variables and no secrets backend. Activation keeps generations, removes stale links and moves a file in its way to `.backup-<name>` |
| nixos-facter | Generates `facter.json`; the framework derives facts from it | Needs root. Hardware only |
| agenix + agenix-rekey | Secrets: encrypt once to master keys, rekeyed per host | The rekey module refuses to evaluate without a master identity, so it is imported only once secrets are configured. NixOS only |
| nix-wrapper-modules | Possible extra adapter for programs configured by flags or env vars | Not implemented |

## 4. Repository layout

One root flake imports the framework and configuration checks directly.

```
.
├── flake.nix                       # declares inputs, sets package policy, imports framework and checks
├── flake.lock                      # pins inputs for deployments and framework checks
├── checks.nix                      # checks about this configuration (checks.<platform>.config, section 12)
├── deployments.nix                 # the inventory (pure data)
├── docs/spec.md                    # this specification
├── overlays/<name>.nix             # nixpkgs overlays listed in framework.overlays; unstable.nix: pkgs.unstable
├── users/<user>/default.nix        # userConf (Hjem class); may import sibling profile files
├── users/<user>/account.nix        # who the user is as a login, the default on every host (pure data)
├── hosts/<host>/facts.nix          # what the host is (pure data)
├── hosts/<host>/facter.json        # optional hardware report; fills gaps in facts.nix
├── hosts/<host>/default.nix        # hostConf for NixOS hosts
├── hosts/<host>/users/<user>.nix   # optional host-specific user override (Hjem class)
├── secrets/<name>.age              # encrypted to the master keys only
├── secrets/rekeyed/<deployment>/   # agenix-rekey output, committed
├── secrets/identities/             # YubiKey identity stubs (no private key material)
└── framework/
    ├── flake-module.nix            # builds outputs from the inventory using root inputs
    ├── lib/capabilities.nix        # the one table of capability kinds
    ├── lib/contract.nix            # typed facts and wants
    ├── lib/facts.nix               # facts.nix + facter.json -> one typed value
    ├── lib/inventory.nix           # schema of deployments.nix
    ├── lib/accounts.nix            # account type: the user's file and the host's options
    ├── lib/typed.nix               # plain data -> typed value; unknown fields fail, naming the file
    ├── lib/check.nix               # mkCheck: a check made of named conditions
    ├── lib/fleet.nix               # inventory + tree -> outputs and checks
    ├── lib/sections.nix            # named, ordered text sections
    ├── lib/modules.nix             # directory -> module set
    ├── home/<program>.nix          # native Hjem modules, one file per program
    ├── system/common/<feature>.nix # base NixOS system modules
    ├── system/nixos/<feature>.nix  # NixOS-only system modules, including providers
    ├── system/wants.nix            # merge wants and check facts and backend availability
    ├── system/optional/<name>.nix  # providers switched on by a flake setting (agenix)
    ├── standalone.nix             # native Hjem user evaluation and manifest conversion
    ├── adapters/                   # NixOS identity, Hjem registration and account wiring
    └── checks/                     # unit checks and a synthetic fleet
```

`home/`, `system/common/` and `system/nixos/` are discovered by one function
and exported as `modules.hjem` and `modules.nixos`. `system/optional/` is not
discovered: its modules are imported by the fleet builder when their flake
setting is present.

The split lets the same general modules serve multiple configurations
without embedding decisions about people or hosts.

**Dependencies.** The root flake declares every input; the single `flake.lock`
pins deployments, operator tools and framework checks.

**One nixpkgs.** Both delivery paths use the root `nixpkgs` input, pinned
to a revision of `nixos-26.05`. The `config` check walks the root lock graph:
every reachable `nixpkgs` edge must resolve to the root's `nixpkgs` node.
This verifies node identity, not content equality. A separate
`nixpkgs-unstable` input supplies individual packages as `pkgs.unstable.<name>`
through `overlays/unstable.nix`, never a whole host or profile.

**Package policy.** Set `framework.overlays` and `framework.nixpkgsConfig`
once at the root. NixOS receives them through `nixpkgs.overlays` and
`nixpkgs.config`; its Hjem users get the system's `pkgs`. Standalone users
share a package set per platform built with the same nixpkgs and policy.

**Updating** happens in the root of the repository:

```sh
nix flake update [<input>]       # moves flake.lock only
nix flake check …                # section 12; checks the root nixpkgs edges
```

The root flake can pass extra values to hostConf and userConf with `framework.moduleArgs`, under names of its choice. Names the framework already provides (`inputs`, `pkgs`, `facts`, `framework`, …) are rejected.

## 5. Layers

| Layer | Kind | Holds | Module class | Lives in |
|---|---|---|---|---|
| homeMod | general | Program modules: mechanism only; options under `homeMod.<program>` | `hjem` | framework |
| systemMod | general | Root config and capability providers | `nixos` | framework |
| userConf | specific | One user's values: profiles, preferences, sources, looks; plus `account.nix` | `hjem`, plus data | config |
| hostConf | specific | One host's values, plus `facts.nix` | `nixos`, plus data | config |

Promotion rule: anything specific to one user or one host stays in its Conf. Once a second user or host needs it, move it into a Mod that exposes options, and leave only the values in Conf.

**R10** makes the rule checkable. A general module contains:

- no value that identifies a person, host, location or checkout (names, paths, e-mail, time zone of a place);
- no taste: colours, fonts, key chords, aliases, flags that change a tool's behaviour. An option for them is fine; its default is "off" or the tool's own default;
- defaults only where they are neutral policy for a *kind* of machine (a server defaults to UTC and networkd) and can be overridden without `mkForce`.

Servers are built from systemMod + hostConf alone; their user list can be empty, and such a host carries no Hjem at all.

### 5.1 System modules

NixOS loads `system/common/` (base packages and Nix settings) and
`system/nixos/` (including capability providers), and the fleet imports
`system/wants.nix` on every NixOS deployment, even without Hjem. Modules
under `system/optional/` load only when their flake setting enables them.
Standalone hosts load none.

### 5.2 Machine kind

Every host states exactly one `kind`: `workstation` or `server`. General modules gate on it; it is a closed enum, so a typo fails. Free-form `tags` exist for user and host configuration; the framework does not interpret them.

## 6. Evaluation model

Each NixOS host is one lazy evaluation, with native Hjem user submodules. On
standalone hosts the user layer is evaluated on its own. Both use `modules.hjem`
and receive `pkgs`, `hjem-lib`, `name`, `facts`, root `inputs`, `framework`,
`secretsDirectory`, and `framework.moduleArgs`. The fleet supplies resolved
`facts` to NixOS and Hjem via special arguments.

- **NixOS:** registration supplies `hjem.extraModules` and `hjem.specialArgs`.
  The deployment adds `users/<user>` and the optional
  `hosts/<host>/users/<user>.nix` to `hjem.users.<user>.imports`.
- **Standalone:** the converter uses `lib.evalModules` with class `hjem`,
  Hjem's common user module, and the same registry and user imports.

Rules:

- **R1. `imports` never depend on the `config` of the evaluation they belong to.** They may depend on data fixed before that evaluation starts: the inventory (users present or not), host facts, the module class, and flake-level settings (`framework.secrets`).
- **R2. Data flows one way per kind.** Facts flow host → user. The enabled users' `homeMod.wants` flow user → NixOS, or to a separate output in standalone mode.
- **R3. Portable Hjem modules do not read NixOS options.** They read `facts`, their own options and portable arguments. The optional `secretsDirectory` locates runtime secrets on the NixOS backend.

Module-system traps met in practice (details in the repository's `reference.md`):

- Hjem builds the type of `hjem.users` from `hjem.extraModules`. A module that sets `extraModules` *and* reads `hjem.users` sees an empty user set. Registration and reading live in separate modules.
- `lib.optional cond x` or `map f (attrNames …)` in a definition set forces `cond` while definitions are collected. Anything derived from the user layer goes behind `lib.mkIf` or is the value of an option.

## 7. User wants and host facts

### 7.1 `homeMod.wants`: what users need from the host

Portable Hjem modules emit `homeMod.wants`. Wants name **capabilities or
facts, not packages** (R4). Host settings, such as a workstation that
needs audio regardless of users, go through ordinary NixOS options or
the provider's `sysMod` options.

```nix
homeMod.wants = {
  services.<name>  = { };                    # system service, e.g. services.hyprland
  pam.<service>    = { };                    # e.g. pam.hyprlock
  portals.<name>   = { };                    # e.g. portals.gtk
  secrets.<name>   = { mode = "0400"; };     # never the value
  facts."<path>"   = { };                    # e.g. facts."gpu.vendor"
};
```

Each entry has `required = true` by default. On NixOS `required = false`
turns a miss into a warning. Standalone exports that field unchanged.

`lib/capabilities.nix` lists the capability kinds used by the wants type
and the system merger. An existing provider can support another name
within its kind. A new kind needs one real user of it, a provider that
fulfils it, and a check of the resulting system configuration. Fact
wants are not capabilities and need no provider.

### 7.2 `facts`: what the host is

Fixed data, never derived from homeMod (R2).

```nix
facts = {
  name = "desktop";            # the deployment name; set by the framework
  hostName = "nixos-desktop";  # network name
  platform = "x86_64-linux";
  managed = "nixos";           # nixos | standalone
  kind = "workstation";        # workstation | server
  tags = [ ];
  location = null;
  virtualisation = "kvm";      # null on bare metal or when unknown
  gpu = { vendor = "amd"; vulkan = null; };   # amd | intel | nvidia | virtual | null
  displays = [ { width = 2560; height = 1440; refresh = 144; } ];   # refresh may be null
  hostKey = null;              # SSH host public key; recipient of this host's secrets
  extra = { };                 # free-form; not validated
};
```

- `facts.nix` is hand-written; `facter.json`, when present, fills in `platform`, `virtualisation`, `gpu.vendor` and `displays`. Hand-written values win.
- **`null` means unknown.** A wanted fact is unavailable if `null`, `false`, an empty string, an empty list or an empty set.
- Both paths receive the same resolved, typed `facts` via special arguments.
- `hostName`, `managed` and `kind` are mandatory; `platform` is mandatory unless a report supplies it.
- **Facts are authoritative.** The `facts` special argument takes precedence over `_module.args.facts` set in a host module. The system's host name and platform must agree with the resolved facts used by the fleet to validate the inventory and assign checks.

### 7.3 NixOS: merging and fulfilling wants

`system/wants.nix` collects only enabled Hjem users with stable source
labels such as `"user alice"`. It exposes a read-only `sysMod.wanted`
with all kinds, including facts. For example:

```nix
sysMod.wanted.services.hyprland = {
  sources = [ "user alice" "user bob" ];
  parameters.required = true;
};
```

One user's `required = true` makes the merged want required. Other typed
parameters must agree: two secret modes for the same name fail with the
host, kind, name, differing field and the two users. Missing required
wants assert; missing optional ones warn. Diagnostics identify the host,
kind, name and sources.

The merger checks wanted facts and reports wanted secrets without an
opt-in backend. Provider modules read the other wants, enable ordinary
NixOS options and check the final options:

- The desktop provider maps Hyprland and Niri to their compositor options
  and checks that wanted portal backends are installed with the portal
  service enabled. It defaults to workstations; a compositor want cannot
  turn a headless server into a desktop.
- The audio provider enables PipeWire when any enabled user wants it, or
  when the host explicitly sets `sysMod.audio.enable = true`.
- The PAM provider creates wanted services and checks the final
  `security.pam.services`.
- The opt-in agenix provider checks ciphertext and sets up runtime
  secrets (section 11).

These are checks of effective system configuration, not a second
registry. Greeter and accounts are configured independently.

### 7.4 Standalone: publishing wants without configuring the host

Each enabled user's `homeMod.wants` is exported as plain typed data at
`wants."<user>@<name>"`. Standalone neither merges users nor checks wants
against the distribution. Evaluating the matching `hjemConfigurations`
entry emits one wants warning listing every kind and name in sorted
order, if any. A disabled user exports `{ }` and an empty manifest and
package list.

## 8. Adapters

User modules use native Hjem options for files, packages and session variables:

```nix
{
  files."<path relative to $HOME>" = { text = "…"; }; # or source, no absolute paths or `..`
  xdg.config.files."<path relative to $XDG_CONFIG_HOME>" = { source = ./config; };
  packages = [ drv ];
  environment.sessionVariables = { NAME = "value"; };
  homeMod.wants = { … };
}
```

| Adapter | Selected by | Output | Notes |
|---|---|---|---|
| NixOS | `managed = "nixos"` | `nixosConfigurations.<name>` | Imports the NixOS registry, the wants merger, hostConf, the package policy, and each deployed user's account as `sysMod.accounts.<user>` definitions (section 10.2). With inventory users: imports Hjem and registers their modules and asserts every deployed user has an account |
| Standalone | users on `managed = "standalone"` hosts | `hjemConfigurations."<user>@<name>"`, `wants."<user>@<name>"` | The converter returns `{ configuration; wants; closure; }`. The CLI consumes only `configuration = { manifest = { version = 3; files = [ … ]; }; packages = [ … ]; }`; the closure realizes its file sources and packages for checks |

Standalone uses the host platform's package set. It filters disabled
files and emits home files followed by XDG cache, config, data and state
files, in the same order as native NixOS Hjem. It rejects duplicate
targets. Both paths reject `..` in the full target, even in a custom XDG
root, while allowing absolute XDG roots. Standalone session variables
also become `environment.d/60-home.conf` for systemd user sessions;
the fish module renders them for the shell on both paths.

Activation tools are exported at the locked revisions:

```sh
nix run <flake>#hjem -- standalone switch --flake <flake> --flake-attr 'hjemConfigurations."<user>@<name>"'
nix run <flake>#agenix -- rekey -a          # with secrets enabled
```

The same `hosts/<host>/users/<user>.nix` is imported on both user paths (R7); it is optional.

## 9. Config generation inside Hjem modules

No custom merge engine, and **no evaluation-time builds (R9)**.

- **Structured formats (TOML, YAML, INI, git config):** a `settings` option typed with `(pkgs.formats.<format> { }).type`; the file is `source = format.generate "<name>" cfg.settings`. Never `builtins.readFile` a generated file: that is import-from-derivation and makes a foreign-architecture host impossible to evaluate. Defaults are values, never a static file concatenated with user settings. The format type validates structure, not the application's key names; where upstream offers a config check, add one.
- **Module options are typed.** `homeMod.fish.aliases` is `attrsOf str`; a misspelled *option* fails. A blanket `settings = attrsOf anything` on every program is not allowed. (Hyprland's `settings` is deliberately free-form: it is passed to `hl.config` as Lua.)
- **Lua:** `lib.generators.toLua`, plus `lib.generators.mkLuaInline` for raw expressions.
- **Text assembled by several modules (fish config, Hyprland Lua, QML):** *named sections*, `sections.<name> = { enable; order; text; }`, rendered in ascending `order`, ties broken by name. `order` uses the `lib.mkOrder` scale (500 before, 1000 default, 1500 after). A section can be replaced (`lib.mkForce`) or switched off (`enable = false`) by name from a host override. This replaces v2's "`types.lines` + `mkOrder`" for this case: `types.lines` cannot address one contribution, and it breaks ties by module order, which is not stable. Plain `types.lines` remains fine for text with one owner.
- **Named dependencies** (rare): `lib.toposort`.

## 10. Deployments

### 10.1 Names

| Term | Meaning | Example |
|---|---|---|
| deployment name | key in `deployments.nix`; output and check name; `facts.name`; directory under `secrets/rekeyed/` | `desktop` |
| host directory | directory under `hosts/`; defaults to the deployment name | `hosts/desktop` |
| host name | `facts.hostName`, the network name | `nixos-desktop` |
| user | directory under `users/`; on NixOS also the account name | `black` |

### 10.2 The inventory

`deployments.nix` is plain data and typed:

```nix
{
  desktop = { users = [ "alice" ]; };
  nas     = { };                                   # no users
  imac    = { users = [ "alice" ]; homes.alice = "/var/home/alice"; };
  work    = { host = "work-laptop"; users = [ "alice" ]; };
}
```

| Field | Default | Meaning |
|---|---|---|
| `host` | the deployment name | host directory |
| `users` | `[ ]` | user directories |
| `homes.<user>` | `/home/<user>` | home directory for standalone delivery. Not allowed on NixOS hosts, where the account defines it |

There is no `adapter`, no `system` and no nixpkgs field: what a host is lives in its facts, and every deployment is built from the one nixpkgs (section 4).

**Accounts.** On a NixOS host, listing a user in `users` also gives them a login there. The account is split by who decides:

| Decided by | Where | What |
|---|---|---|
| the user | `users/<user>/account.nix`, plain data | who they are: `description`, `uid`, `shell` (`bash`, `fish` or `zsh`), `authorizedKeys`, `hashedPassword`, `hashedPasswordFile` |
| the host | `sysMod.accounts.<user>` in `hosts/<host>/default.nix` | what they may do there: `groups`; extra `authorizedKeys`; a password for a throwaway guest; an override of a single value such as `shell` |

- The fleet builder reads the shared account file wherever the user is deployed. On NixOS it becomes `sysMod.accounts.<user>` defaults: single values yield to the host's own, lists such as keys add up. On standalone hosts the file is type-checked but no account is created or changed.
- The uid lives in the account file, so by default a user has the same uid on every host and files keep their owner when they move between hosts (Q13). It is a default, not a guarantee: a host may override any single value, the uid included (an override to another uid evaluates). The reference configuration's `config` check compares only the identity fields, uid, description and shell, across hosts; credentials and keys are not compared. A shell compares by its identity, not by its package name: `shell = "bash"` installs `bashInteractive`, whose package name `bash-interactive` counts as `bash`.
- Group membership grants rights on one machine, so only that machine grants it: `groups` in an account file is rejected, as is `services` (a user asks for system services through `homeMod.wants`, section 7.1) and any other field the account type does not know. The error names the file and the field.
- A host may declare accounts of its own that belong to no user directory, such as an administrator login. A deployed user with neither an account file nor a host account fails the NixOS adapter's assertion (section 8), which names user and host.
- An account file is data, like the inventory, and not part of the Hjem user evaluation. The system learns identity from this file and capabilities from the user's wants.

### 10.3 Outputs and checks

| `facts.managed` | System output | Users |
|---|---|---|
| `nixos` | `nixosConfigurations.<name>` | inside the system, through Hjem |
| `standalone` | none | `hjemConfigurations."<user>@<name>"`, `wants."<user>@<name>"` |

`systems` is derived from the hosts' platforms. Each system toplevel has a `checks.<platform>."nixos-<name>"` check, and each standalone user has a `"home-<user>@<name>"` check. The root also exports `checks.<platform>.config` (section 12).

The builder rejects an unknown host or user; a user listed twice; `homes`
for an unlisted user, a relative home, or `homes` on NixOS; a missing
`default.nix` on NixOS or an unexpected `default.nix` on a standalone
host; a misspelled inventory field; two deployments with the same network
host name; `moduleArgs` that shadow framework arguments; and unknown
fields in an account file on either path. On NixOS it also asserts that
every deployed user has an account, even when that user's Hjem layer is
disabled.

The framework's flake module refuses two configurations before it exports any host. Check platforms come from the flake's `systems` list, which defaults to the fleet's platforms, so either would let `nix flake check` report success while running no check for the hosts concerned:

- **An empty inventory.** There is no deployment, so no platform and no check at all, the config check included.
- **A `systems` list that omits a deployment's platform**, for example one forced to `[ ]` or to another architecture only. Additional platforms are allowed.

Rolling out starts with `nixos-rebuild --target-host` (Q3).

### 10.4 Why not clan (yet)

Clan's inventory keeps per machine `tags`, `machineClass`, `deploy.targetHost`, `description`; roles belong to service instances, not machines. We keep the same split (machine properties in facts, including `tags`; no machine-level roles), so moving later is mechanical. Clan itself brings its own secrets, networking and deployment tooling, which the current fleet does not need.

## 11. Secrets

Implemented for NixOS hosts; opt-in.

- **Tools:** agenix + agenix-rekey, `storageMode = "local"`: rekeyed copies are committed under `secrets/rekeyed/<deployment>/`.
- **Enabling:** `framework.secrets = { directory = ./secrets; masterIdentities = [ … ]; extraEncryptionPubkeys = [ … ]; }` in the config flake. Until then no agenix module is imported. On NixOS, the wants merger uses the presence of the opt-in module's `sysMod.secrets.directory` option to detect the backend; missing backend is an error for a required want and a warning for an optional one.
- **Master keys**, in order:
  1. **YubiKey** via age-plugin-yubikey, in `masterIdentities`; its identity stub goes in `secrets/identities/`.
  2. **1Password SSH key** via age-plugin-1p: a plain SSH public key in `extraEncryptionPubkeys`. It cannot be an equal master, because rage cannot combine `-j` plugins with identities.
  3. **Offline age key** stored as a 1Password document: last resort.
- **Targets:** every NixOS host is a recipient through its SSH host key, stated as `facts.hostKey`. Without it agenix-rekey uses a placeholder and warns.
- **Provider** (`system/optional/agenix.nix`): for a wanted secret `<name>` with `secrets/<name>.age`, it declares `age.secrets.<name>` using the wanted mode. Missing ciphertext asserts or warns according to `required`.
- **One reader per secret.** The owner defaults to the requesting user. With the provider enabled, a second requester is an error even when ciphertext is missing; give users separate secrets.
- **Interface:** `config.homeMod.secretPath "<name>"` is a **path**, normally `/run/agenix/<name>`, never the secret value. The provider asserts that a wanted secret's path is not moved. Without a backend the function throws if called; merely exporting a standalone secret want does not call it (R8).
- **Operator tools:** `nix run .#agenix -- edit secrets/<name>.age`, `nix run .#agenix -- rekey -a`.
- **Runtime:** hosts decrypt at activation with their own key. The YubiKey is only needed to edit or rekey.
- **Not covered:** standalone secrets backends, generated secrets and distro provisioning.
- **Known exception to R8-in-spirit:** a throwaway VM may carry a password hash in the store (`hashedPassword`, set by that host in `sysMod.accounts.<user>`); real hosts use `hashedPasswordFile` from a secret.

## 12. Testing

Decided at evaluation time unless stated otherwise. The test run is:

```sh
nix flake check --no-build --all-systems --no-update-lock-file --option allow-import-from-derivation false <flake>
```

Run this at the root. The real configuration and framework checks use the
same lock; `--no-update-lock-file` fails instead of completing it silently.

- **Framework unit checks:** inventory and platform-list guards (`flake-inventory`), facts, sections and individual Hjem modules.
- **Synthetic fleet:** `ws-1`, `srv-1`, `sec-1`, `srv-arm` and `sa-ws` use the real builder, with separate fleets for specialized and refusal cases. Checks cover a headless server, account validation even with Hjem disabled, package policy on both paths, and authoritative host facts. `wants-merge` checks provenance, parameter conflict, missing facts and omission of disabled users; `every-kind-has-provider` checks real provider output against the capability table.
- **Build-time checks:** `fleet-secret-decrypts` decrypts a rekeyed fixture secret using the fixture host key. `standalone-manifest` checks user-file parity and the standalone session environment, then validates the manifest against the pinned Hjem CUE schema and compares realized file contents.
- **Config checks:** one check per system toplevel or standalone user (section 10.3). `checks.nix` checks reachable `nixpkgs` edges, `black`'s account identity, `pkgs.unstable`, headless server behavior, workstation session delivery and NixOS assertions.
- The condition checks use `mkCheck` (`lib/check.nix`) to name the condition that failed.

These checks alone do not prove that a system boots, a home activates
successfully, or the distribution fulfils a standalone user's wants.

## 13. Rules summary

- R1. `imports` never depend on the config of their own evaluation; they may depend on the inventory, facts and flake settings.
- R2. Facts flow host → user; enabled users' `homeMod.wants` flow user → NixOS or a standalone output.
- R3. Portable Hjem modules do not read NixOS options.
- R4. Wants list host capabilities or facts, never packages.
- R5. Packages are Nix derivations on every host.
- R6. On NixOS, required misses assert and optional misses warn. Standalone reports wants without judging fulfilment.
- R7. Host-specific user overrides are Hjem modules that both user paths import.
- R8. Secrets are runtime paths, never values in the store.
- R9. No evaluation-time builds: never read a generated file back during evaluation.
- R10. General modules carry no identifying value and no taste; defaults are neutral and overridable (section 5).
- R11. Delivery wiring selects modules; NixOS providers fulfil wants and check the final options.
- R12. Specific data is typed: facts, wants, account files and the inventory fail on unknown fields and kinds, and the inventory on unknown hosts and users.
- R13. Facts are authoritative: a system may not contradict them.
- R14. One nixpkgs and one package policy (`framework.overlays`, `framework.nixpkgsConfig`) for NixOS systems and standalone users; newer software enters as single packages, never as a second channel (section 4).
- R15. Who a user is lives in their account file, the default on every host they are deployed to; a host may override a single value, and what the user may do there (`groups`) is that host's decision (section 10.2).

## 14. Build order and status

1. **NixOS only.** Done: reference workstation and server; four layers; kinds `services`, `pam`, `portals`, `secrets`; facts.
2. **Facts + wants.** Done: `facter.json` feeds facts; NixOS merges enabled users' wants with provenance and checks final system options.
3. **Off NixOS.** Hjem standalone delivers user configurations and exposes wants as data; the distribution owns the system.
4. **Secrets.** Implemented for NixOS; the fixture covers rekeyed ciphertext, mode, owner, runtime path and decryption. No real keys are part of the migration.
5. **Scale out.** Inventory validation, per-deployment checks, shared accounts and package policy are in place. Rollout metadata and tooling remain open (Q3).

## 15. Open questions

- **Q1–Q2, Q5.** Closed (Hjem standalone exists; output is `hjemConfigurations."<user>@<name>"`; relative path inputs work).
- **Q3. Rollout.** Tool (`nixos-rebuild --target-host`, deploy-rs, colmena, clan), target address and login, build host, privilege, health checks and rollback. Deployment metadata belongs in the inventory, not in facts.
- **Q4.** Is age-plugin-1p mature enough? Keep the offline key either way.
- **Q6.** A secrets backend for standalone users, if needed.
- **Q7.** Decided: one stable base and one unstable package overlay. Per-deployment nixpkgs stays out until a host needs a different NixOS release as a whole.
- **Q8.** `hardware.facter.reportPath` (nixpkgs' auto-configuration from the report) is not enabled on the reference hosts, because it also changes kernel-module and DHCP settings. Decide per real host.
- **Q9.** A user delivered standalone on an otherwise NixOS-managed host needs per-user delivery metadata.
- **Q10.** Two providers for one capability (two compositors, two secret backends): choose explicitly if more than one option can fulfil the same want.
- **Q11. Lifecycle.** Renaming a deployment moves `secrets/rekeyed/<name>`; removing one stops producing outputs but cleans nothing on the machine. Write down the retirement order (revoke access, remove secrets and accounts, then the inventory entry). Each host owns its `system.stateVersion`; a nixpkgs upgrade must not change it.
- **Q12. Key loss and rotation.** Rekeying does not revoke what an old key could read from git history; rotating means changing the credential. Define the procedure for a lost YubiKey, a reinstalled host (new host key) and a compromised host.
- **Q13. Identity across hosts.** Partly decided in v4: the uid lives in the user's account file and is the default on every host the user is deployed to, though a host can still override it (section 10.2). Open: GID policy, whether a host should be allowed to override the uid, and login names when a home is shared or a name differs per host.
- **Q14.** Whether to verify the exported wants on standalone hosts with a separate operator tool.

## 16. Changes from earlier versions

### 16.1 Changes to the specification in v3

| v2 | v3 | Reason |
|---|---|---|
| `deployments.nix` entries carry `adapter` and `system` | Only `host`, `users`, `homes`; `facts.managed` selects adapters | Three places could disagree |
| `requires` as mixed shapes (`portals` a list, `udev.rules`, `setuid`) | Uniform `<kind>.<name> = { required; … }`; kinds from one table; unused kinds removed | One code path; no kind without consumer and provider |
| New capability type once two modules need it | One consumer plus one real provider, both checked | A kind nobody can fulfil is worse than a missing one |
| `reconcile { requires, provides, facts }` | `reconcile { host, requests, provides, facts }` with requests by source and a per-source verdict | Provenance; several users per host |
| `facts` example with concrete values only | Typed, `null` = unknown, read-only inside the system, `name`, `kind`, `tags`, `hostKey` added | Requirements must be able to fail; modules need a machine kind |
| "On system-manager hosts: the same" (providers) | Capabilities there are declared in hostConf | No provider uses only the portable option subset |
| Ordering text with `types.lines` + `mkOrder` | Named sections with `order` and `enable` for assembled text | Addressable contributions; stable ties |
| `files` relative path, base unspecified | Relative to `$HOME`, validated | Matches Hjem |
| Output interface `files`, `packages`, `requires` | plus `environment` | Needed by every shell and editor setup |
| Standalone: "hjem manifest + activation", decrypts secrets | Hjem standalone value; no secrets on that path | Upstream flow exists; no backend for secrets |
| Generated secrets via agenix-rekey generators | Not part of the contract yet | No consumer |
| Per-module `evalModules` tests for systemMod | A synthetic fleet exercising system modules through real hosts | System modules only mean something inside a system |
| Config checks build every toplevel in CI | Each toplevel *is* a check | No separate CI definition needed |
| R1–R8 | R1 reworded; R9–R13 added | Sections 5–7 |

### 16.2 Repairs to the first implementation

These were defects of the code, not of v2: fulfilment inside the adapter (v2 already assigned it to systemMod); `//`-merging of requirements; builders inside `deployments.nix`; hard-coded host names in checks; `readFile` of generated files (v2 already prescribed `pkgs.formats`); free-form `settings` everywhere; personal values inside framework modules; facts with defaults and two shapes; a standalone adapter without activation or warnings; `mkIf` gates presented as system-manager support; request-driven `openssh`/`greetd`/`qemu-guest` entries nobody requested. `AUDIT.md` in the repository lists each with its fix.

### 16.3 Changes in v4

| v3 | v4 | Reason |
|---|---|---|
| Every NixOS hostConf declares the login of each user it receives (`sysMod.accounts.<user>`) | `users/<user>/account.nix` says who the user is, as the default on every host the inventory deploys them to; the host decides `groups` and may add keys, a guest password, single overrides and accounts of its own. Accounts are created on NixOS hosts only. `groups`, `services` and unknown fields in an account file are rejected, naming the file | One identity per person; a new host needs no account text; the uid is shared by default; group membership is the host's grant |
| One nixpkgs; its reference and update left open (the implementation pinned a release tarball) | A branch reference (`nixos-26.05`) moved by `nix flake update`; the framework's `nixpkgs` input follows it; `sync-framework-lock` re-locks the framework's lock from the root's and compares the two path by path, as the config check does; the config check also fails when any input's `nixpkgs` stops following the root's | Updating is one command, and the framework's checks keep testing what is deployed |
| Overlay and unfree policy open; NixOS users got the system's `pkgs`, standalone users plain `legacyPackages` (Q7) | `framework.overlays` and `framework.nixpkgsConfig`, the same for NixOS systems, system-manager systems and standalone users | A package set that differs per path breaks only on some kinds of host |
| Mixed channels open (Q7) | One channel; single newer packages as `pkgs.unstable.<name>` from `nixpkgs-unstable` | A channel per host needs a nixpkgs per deployment and a system-manager release for each |
| Config checks: one per deployment | Plus `checks.<platform>.config` on the real configuration | Properties of the actual fleet (locks, identity, a headless server) are not visible in fixtures |
| Spec kept outside the repository | `docs/spec.md`, versioned with the code | It changes in the same commit as what it describes |
| Trap: a `{ }` default on a submodule-typed option bypasses the type | Removed | Not demonstrated: a direct module evaluation returned the nested default |
| Nothing refused an empty inventory or a `systems` list without a deployment's platform | The flake module refuses both before it exports any host | Either would report passing checks while running none for the hosts concerned |
| R1–R13 | R12 covers account files; R14 and R15 added | Sections 4 and 10.2 |

### 16.4 Single-flake, native Hjem cutover

The root flake and lock replaced the nested framework flake. NixOS is now
the only managed system path; native Hjem modules serve NixOS and
standalone users, and only enabled users' wants drive system capabilities.
NixOS providers check their own options, while standalone publishes wants
without configuring or checking the distribution.

## 17. References

- [feel-co/hjem](https://github.com/feel-co/hjem) (`docs/inputs/standalone.md`), [feel-co/smfh](https://github.com/feel-co/smfh)
- [hercules-ci/flake-parts](https://github.com/hercules-ci/flake-parts)
- [numtide/system-manager](https://github.com/numtide/system-manager) (`nix/lib.nix`, release branches)
- [numtide/nixos-facter](https://github.com/numtide/nixos-facter)
- [ryantm/agenix](https://github.com/ryantm/agenix) · [oddlama/agenix-rekey](https://github.com/oddlama/agenix-rekey)
- [str4d/age-plugin-yubikey](https://github.com/str4d/age-plugin-yubikey) · [Enzime/age-plugin-1p](https://github.com/Enzime/age-plugin-1p)
- [RFC 189 Contracts](https://github.com/NixOS/rfcs/pull/189) and [ibizaman/selfhostblocks](https://github.com/ibizaman/selfhostblocks): request/result split, provider modules, behaviour tests
- [nix-community/srvos](https://github.com/nix-community/srvos): server baseline, one machine type per host
- [Mic92/dotfiles](https://github.com/Mic92/dotfiles): one check per machine
- [clan inventory](https://docs.clan.lol): machine fields, tags, roles on service instances
