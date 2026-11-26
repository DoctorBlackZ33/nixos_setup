# NixOS infrastructure and standalone Hjem

**Mod is general, Conf is specific.** `framework/` holds general modules,
shared types and delivery wiring. Everything else in this repository is values:
who runs where, what each host is, who each user is and what they want.

`docs/spec.md` describes the current architecture and changes with the code.
`AUDIT.md` records earlier fixes. `reference.md` documents the inputs,
options, outputs, commands and module-system traps.

```
.
├── flake.nix                       # declares inputs, sets package policy, imports framework and checks
├── flake.lock                      # pins inputs for both deployments and framework checks
├── checks.nix                      # checks about this configuration (config)
├── deployments.nix                 # the inventory: which users run on which host
├── docs/spec.md                    # the architecture spec
├── overlays/unstable.nix           # pkgs.unstable.<name>: single packages from nixos-unstable
├── users/<user>/                   # userConf: profiles, preferences, sources
├── users/<user>/account.nix        # who the user is: the default login on every host
├── hosts/<host>/facts.nix          # what the host is (data)
├── hosts/<host>/facter.json        # optional hardware report, fills gaps in facts
├── hosts/<host>/default.nix        # hostConf (NixOS only)
├── hosts/<host>/users/<user>.nix   # optional: this user on this host
└── framework/
    ├── flake-module.nix            # inventory + tree -> outputs, checks, tools
    ├── lib/                        # shared types, facts, accounts, fleet, sections
    ├── home/<program>.nix          # native Hjem modules (homeMod.<program> options)
    ├── system/common/              # base NixOS system modules
    ├── system/nixos/               # NixOS-only system modules and capability providers
    ├── system/wants.nix            # NixOS: merge and check enabled users' wants
    ├── system/optional/            # providers switched on by a flake setting (secrets)
    ├── standalone.nix             # native Hjem user -> manifest, packages and wants
    ├── adapters/                   # NixOS account and Hjem registration wiring
    └── checks/                     # unit checks and a synthetic fleet
```

## How a host is built

`facts.managed` in `hosts/<host>/facts.nix` decides everything; the inventory
never repeats it.

| `managed` | System | Users |
|---|---|---|
| `nixos` | `nixosConfigurations.<name>` | inside the system, through Hjem |
| `standalone` | none | `hjemConfigurations."<user>@<name>"`, `wants."<user>@<name>"` |

`facts.kind` (`workstation` or `server`) is what general modules gate on: the
network backend, sshd, the server baseline, and whether the host offers a
graphical session at all.

The root flake exports the discovered modules as `modules.nixos` and
`modules.hjem`. NixOS and standalone import the same Hjem modules, user
profiles and optional host user overrides.

## What users want from the host

User modules declare capabilities or facts they need; system settings belong
in the host's NixOS configuration. For example:

```nix
homeMod.wants.services.hyprland = { };            # a system service
homeMod.wants.portals.gtk = { };                  # a desktop portal backend
homeMod.wants.pam.hyprlock = { };                 # a PAM service
homeMod.wants.secrets.token = { mode = "0400"; }; # a secret, as a runtime path
homeMod.wants.facts."gpu.vendor" = { };           # a host fact that must be known
# every entry accepts `required = false`: a miss then only warns
```

- NixOS merges the wants of enabled Hjem users into `sysMod.wanted`. Each
  entry records `sources` (for example, `"user alice"`) and `parameters`;
  one required want makes it required, and differing parameter values are
  an error naming both users.
- Providers in `framework/system/nixos/` inspect the merged wants and set
  ordinary NixOS options. Required misses fail; optional ones warn. The
  desktop provider defaults to workstations: a user who wants a compositor
  cannot turn a headless server into a desktop. PipeWire is enabled by a
  user want or explicitly with `sysMod.audio.enable = true`.
- Facts are typed. A wanted fact is unavailable if it is `null`, `false`,
  an empty string, an empty list or an empty set.
- Standalone only exports each user's wants as data. Evaluating the
  corresponding `hjemConfigurations` entry warns once if the user wants
  anything, but this flake does not check or configure the distribution's
  system. Disabled users emit no wants, files or packages.

Inspect a host:

```sh
F='path:/home/black/experimental'
nix eval --json "$F#nixosConfigurations.desktop.config.sysMod.wanted"
```

## Common tasks

**Add a NixOS host.** Create `hosts/<host>/facts.nix` (`hostName`, `managed`,
`kind`, and `platform` unless a report supplies it) and
`hosts/<host>/default.nix` (hardware, `system.stateVersion`, the groups of the
users it receives), then add one line to `deployments.nix`. Outputs and its
check appear by themselves. Optionally generate the hardware report on the
machine:

```sh
sudo nix run nixpkgs#nixos-facter -- -o facter.json   # then commit it as hosts/<host>/facter.json
```

**Put a user on a host.** Three files, each deciding one thing:

- `deployments.nix` places the user: add the name to that deployment's `users`.
- `users/<user>/account.nix` says who the user is, once, as the default for
  every host: `description`, `uid`, `shell` (`bash`, `fish` or `zsh`),
  `authorizedKeys`, `hashedPassword`, `hashedPasswordFile`.
- The host's `default.nix` decides what the user may do there:
  `sysMod.accounts.<user>.groups`. It may also add `authorizedKeys`, set a
  password for a throwaway guest, override a single value (`shell`, even
  `uid`), or declare an account of its own that has no `users/` directory.

```nix
# users/black/account.nix
{
  description = "Black";
  uid = 1000;
  shell = "fish";
}

# hosts/common/vm.nix, imported by both reference hosts
sysMod.accounts.black.groups = [ "wheel" "networkmanager" "video" "input" ];
```

`groups` or `services` in an account file, or a misspelled field, fails the
build with the file and the field named. On a NixOS host, a deployed user who
has no account at all is reported by name, even if their Hjem profile is
disabled. On standalone hosts the login belongs to the distribution; the
account file is checked there but not applied.
`hosts/<host>/users/<user>.nix` is optional and holds what differs for the
user layer on that host.

**Add a non-NixOS host.** Create `facts.nix` with `managed = "standalone"`
and no `default.nix`. Add the deployment and its users to the inventory.
Use `homes.<user>` there for an absolute path other than `/home/<user>`.
Inspect `wants."<user>@<name>"` for what the user expects from the host, then
on that machine:

```sh
nix run "$F#hjem" -- standalone switch --flake "$F" --flake-attr 'hjemConfigurations."<user>@<name>"'
```

**Add a program.** Drop `framework/home/<program>.nix`; it is discovered.
Declare program options under `homeMod.<program>`. Use Hjem's `packages`,
`environment.sessionVariables`, `xdg.config.files` (relative to `$XDG_CONFIG_HOME`)
and `files` (relative to `$HOME`) for output. Structured config uses `settings` typed with `pkgs.formats` and
`format.generate` (never read a generated file back); text assembled from
several modules uses named `sections`. No user-, host- or checkout-specific
value belongs in it, not even as a default.

Firefox policies are installed by the nixpkgs Firefox package wrapper on
both NixOS and standalone homes. `homeMod.firefox.enable = true` requires a
wrapper-capable `homeMod.firefox.package`: `null` cannot apply policies to a
distro-installed binary. Inspect the effective policies at `about:policies`.

**Take a package from unstable.** Every host is built from the one nixpkgs in
`flake.nix`, the `nixos-26.05` branch. A single newer package comes from the
`nixpkgs-unstable` input as `pkgs.unstable.<name>`:

```nix
packages = [ pkgs.unstable.<name> ];                   # in a user profile
environment.systemPackages = [ pkgs.unstable.<name> ]; # in a hostConf
```

`overlays/unstable.nix` provides it and is listed in `framework.overlays` in
`flake.nix`. Overlays and nixpkgs settings such as `allowUnfree` belong there
(`framework.overlays`, `framework.nixpkgsConfig`), because from there they
reach NixOS systems and standalone users alike. A whole host or profile
stays on the stable branch.

**Add a capability.** For a new *name*, update the provider for that kind
to enable it and check the final NixOS option state. For a new *kind*, add
an entry to `framework/lib/capabilities.nix`, a provider, and a check that
exercises the resulting system configuration.

**Pass your own inputs to modules.**
`framework.moduleArgs = { flakeInputs = inputs; };` in `flake.nix` makes
`flakeInputs` an argument of hostConf and userConf. Names the framework already
uses (`inputs`, `pkgs`, `facts`, `framework`, `secretsDirectory`, `osConfig`,
`name`, `hjem-lib`) are rejected.

## Reference deployments

| Name | What it shows |
|---|---|
| `desktop` | The libvirt guest as a workstation: facts from `facter.json`, greeter, development tools, host-enabled audio, `black` with Hyprland and Quickshell |
| `latitude` | The bare-metal Dell Latitude 5420: ZFS root on a dedicated NVMe partition, systemd-boot on the shared ESP (chainloaded from Arch's GRUB), greeter, audio and the same `black` session |
| `server` | The same guest as a server: networkd, no compositor, no compilers; `black` gets only the shell profile because the user profiles gate on `facts.kind` |
| `dev-vm` | The development VM as a workstation, with virtual graphics and `black`'s session |

All four deployments are NixOS. Standalone is exercised by the synthetic
fleet rather than deployed to a real host here.

`black`'s account (uid 1000, fish) comes from `users/black/account.nix`; the
two guests import `hosts/common/vm.nix`, which adds the same groups and the
guest's password. Both keep password SSH for the throwaway guest. A real host
gets keys from the user's `authorizedKeys`, plus any its own
`sysMod.accounts.<user>.authorizedKeys` adds, and leaves password logins off;
the build refuses a key-only sshd that nobody could log into. `latitude` is a
real host: its password hash lives in `hosts/latitude/default.nix` until a
`hashedPasswordFile` secret exists, and it runs no sshd. Arch's GRUB owns
`/boot/grub` and carries a persistent `NixOS (systemd-boot)` chainload entry
in `/etc/grub.d/40_custom`; NixOS owns `/boot/loader` and `/boot/EFI/systemd`,
so an Arch `grub-mkconfig` never overwrites the NixOS menu.

## Secrets

Off by default. Once a master identity exists, set in `flake.nix`:

```nix
framework.secrets = {
  directory = ./secrets;
  masterIdentities = [ ./secrets/identities/yubikey.pub ];       # identity stub
  extraEncryptionPubkeys = [ "ssh-ed25519 AAAA... 1Password" ];  # backup recipient
};
```

and give each NixOS host its SSH host public key as `hostKey` in `facts.nix`.
A user module declares `homeMod.wants.secrets.<name> = { };` and reads
`config.homeMod.secretPath "<name>"` (`/run/agenix/<name>`); the value never
enters the store. `nix run .#agenix -- edit secrets/<name>.age` and
`nix run .#agenix -- rekey -a` are the operator commands. Give each user a
separate secret; a wanted secret may have only one reader. Only NixOS hosts
have a secrets backend, and `homeMod.secretPath` throws without one.

## Checks

```sh
nix flake check --no-build --all-systems --no-update-lock-file --option allow-import-from-derivation false "$F"
```

evaluates everything:

| Check | What it covers |
|---|---|
| `nixos-<name>`, `home-<user>@<name>` | the NixOS system toplevel or a standalone user's files and packages |
| `config` | this configuration (`checks.nix`): every input takes nixpkgs from the root (an input whose `nixpkgs` leads elsewhere is reported as `different at: <input path>`); `black` has the same uid, description and shell on every host (credentials and keys are not compared); `pkgs.unstable` is newer than the base on every host; the server stays headless; the graphical layer reaches the workstation only; no NixOS assertion fails |
| `framework-*` | framework checks against the same root lock, including inventory guards, account validation, package policy, wants merging, provider coverage and standalone manifest parity |

Without `--no-build` it also builds every system; `--no-update-lock-file`
makes the run fail instead of changing a lock. The synthetic fleet in
`framework/checks/fleet` runs NixOS and standalone hosts on two architectures
through the same code as the real inventory, including cases that must be
refused.

## Updating

Every host and user is built from the root `nixpkgs` input, the `nixos-26.05`
branch. If another input's `nixpkgs` stops following it, the `config` check
fails and names the input. Update the pins from the repository root:

```sh
nix flake update                 # all inputs; or one: nix flake update nixpkgs
nix flake check --no-build --all-systems --no-update-lock-file --option allow-import-from-derivation false
```

Commit `flake.lock` with any input changes. After changing the input list,
run `nix flake lock`. Updating only `nixpkgs-unstable` moves the packages
taken from unstable, not the stable base.

## Activation

Nothing in this repository switches a system by itself.

```sh
sudo nixos-rebuild switch --flake 'path:/home/black/experimental#desktop'
```

`hjem standalone switch` keeps generations (`generations`, `rollback`), removes
links that are no longer configured, and moves a file that is in its way to
`.backup-<name>` next to it. Before the first switch of a NixOS host, look for
links left by an earlier Home Manager setup.
