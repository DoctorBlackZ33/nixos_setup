# Nix and flake-parts reference

## 1. Nix expression lookup

### Lexical forms

| Form | Meaning / exact rule | Minimal example |
|---|---|---|
| `# comment` / `/* comment */` | Line / nested block comment; whitespace is otherwise insignificant. | `x = 1; # note` |
| `name` | Identifier: starts with a letter or `_`; subsequent characters may include letters, digits, `_`, `'`, `-`. Keywords (`let`, `in`, `if`, `then`, `else`, `with`, `rec`, `assert`, `or`) are not identifiers in keyword positions. | `my-value` |
| `a.b.c` | Attribute path; selection is lazy and errors if a selected attribute is absent. Quote a non-identifier key. | `pkgs.hello`; `x."a-b"` |
| `"a-b" = v;` / `${expr} = v;` | Quoted / interpolated attribute name in a set. `${expr}` must evaluate to a string or coercible value. | `{ "x-y" = 1; }` |
| `42`, `-3`, `true`, `false`, `null` | Integer, unary-negated integer, booleans, null. | `enabled = true;` |
| `"text ${expr}"` | Double-quoted string; `${...}` interpolation is evaluated and coerced to a string. `\n`, `\t`, `\"`, `\\` are escapes. | `"system = ${system}"` |
| `''text ${expr}''` | Indented (multi-line) string; common indentation is stripped; interpolation works. Escape interpolation as `''${...}`. | `text = ''\n  line\n'';` |
| `/absolute/file`, `./relative/file`, `../parent/file` | Path literal; relative paths resolve relative to the file containing the expression and are copied/content-addressed when used as a flake input. | `./framework/home/git.nix` |
| `https://...`, `git+https://...`, `github:owner/repo` | URI-like literals are accepted in contexts that expect a URI; quote them in attr values for unambiguous strings. Flake refs use the URI grammar in §3. | `nixpkgs.url = "...";` |
| `<name/path>` | Angle-bracket path searched through `NIX_PATH`; impure and unavailable in pure flake evaluation unless supplied. | `import <nixpkgs> {}` |
| `[ e1 e2 ]` | List; elements are separated by whitespace, not commas. Elements are lazy. | `[ pkgs.git pkgs.jq ]` |
| `{ a = e; b = e; }` | Attribute set; bindings require semicolons. Attribute values are lazy. | `{ enable = true; }` |
| `rec { a = 1; b = a + 1; }` | Recursive set; bindings may refer to sibling bindings in the same set. Plain sets cannot self-reference. | `rec { a = 1; b = a + 1; }` |
| `let b = e; c = e; in body` | Lexically binds names; all bindings are visible in `body` and mutually visible within the `let`; semicolons terminate bindings. | `let x = 2; in x * 3` |
| `with set; body` | Adds `set` attributes to lexical lookup for `body`; does not copy or merge the set. Nested `with` can hide names; explicit `set.name` is clearer. | `with pkgs; [ git jq ]` |
| `inherit x y;` / `inherit (set) x y;` | Shorthand binding: `inherit x` means `x = x`; parenthesized form takes names from another expression. | `let inherit (pkgs) git jq; in git` |
| `f arg` | Function application; whitespace separates function and argument; application is left-associative. | `(x: x + 1) 4` |

### Functions, patterns, control

| Form | Semantics |
|---|---|
| `x: body` | Unary function. Functions are first-class and lazy; use `f x` to apply. Multi-argument functions are curried (`a: b: a + b`). |
| `{ a, b }: body` | Attribute-set pattern; caller must provide `a` and `b` and no unknown attributes unless `...` is present. |
| `{ a, b ? default, ... }:` | `?` supplies a value only when the named argument is absent; `...` accepts extra attributes without binding them. Defaults are lazy. |
| `args@{ a, b ? 1, ... }: body` | Named pattern binding: `args` receives the complete argument set while `a`/`b` are destructured. |
| `f { a = 1; }` | Attribute-set argument is one value; braces do not mean multiple positional arguments. |
| `if cond then yes else no` | Only the selected branch is evaluated. `cond` must be a boolean. |
| `assert cond; expr` | Checks `cond` before evaluating `expr`; throws if false. Common in module definitions and derivation metadata. |
| `throw "message"` / `abort "message"` | `throw` raises an evaluation error; `abort` terminates evaluation immediately. Neither returns a value. |
| `attrs.key or fallback` | Attribute-selection fallback (not boolean OR): evaluates `fallback` only if `key` is absent. For dynamic keys use `attrs ? key`. |
| `builtins.hasAttr name attrs` | Explicit attribute existence test; `attrs ? name` is the concise form. |

### Operators and precedence (high to low)

Precedence 1 binds tightest. The examples were evaluated with Nix 2.34, with
`s = { y = 1; h = x: x * 2; }`, `f = x: x + 1` and `g = x: y: x - y`.

| Precedence | Operators / form | Associativity | Meaning; how an example groups |
|---:|---|---|---|
| 1 | `a.b`, `a."key"`, `a.b or d` | none | Attribute selection; `or d` belongs to the selection and is used only when the path is missing. `f s.y` is `f (s.y)`; `f s.x or 0` is `f (s.x or 0)`; `s.h 3` is `(s.h) 3`. |
| 2 | `f x` | left | Function application. `g 5 3` is `(g 5) 3`. |
| 3 | `-x` | none | Arithmetic negation. `-f 3` is `-(f 3)`. |
| 4 | `a ? b` | none | Has attribute. `!s ? y` is `!(s ? y)`; `s ? y == true` is `(s ? y) == true`. |
| 5 | `++` | right | List concatenation; it does not merge attribute sets. `[ 1 ] ++ [ 2 ] * 3` fails in the multiplication, whose first argument is `[ 1 2 ]`. |
| 6 | `*`, `/` | left | Multiplication, division. `1 + 2 * 3` is `7`. |
| 7 | `+`, `-` | left | Addition (also string and path concatenation), subtraction. `10 - 2 - 3` is `5`. |
| 8 | `!x` | none | Boolean negation. `!true == false` is `(!true) == false`, so `true`. |
| 9 | `//` | right | Shallow attribute-set update: keys on the right win; nested sets are replaced, not merged (`lib.recursiveUpdate` merges deeply). `a // b == c` is `(a // b) == c`. |
| 10 | `<`, `<=`, `>`, `>=` | none | Ordering comparison. `1 < 2 == true` is `(1 < 2) == true`; `1 < 2 < 3` is a syntax error. |
| 11 | `==`, `!=` | none | Equality, inequality. `1 == 1 && false` is `(1 == 1) && false`; `1 == 1 == true` is a syntax error. |
| 12 | `&&` | left | Logical AND; the right side is evaluated only when needed. `true \|\| false && false` is `true \|\| (false && false)`. |
| 13 | `\|\|` | left | Logical OR; the right side is evaluated only when needed. |
| 14 | `->` | right | Logical implication, `a -> b` is `!a \|\| b`. `false -> true && false` is `false -> (true && false)`, so `true`; `false -> false -> false` is `false -> (false -> false)`, so `true`. |

Use parentheses around mixed arithmetic, list concatenation, updates, and conditionals; e.g. `((base // override) // extra)` and `if ok then (a ++ b) else []`. `=` is a set/`let` binding delimiter, `:` introduces a function, and `;` terminates a binding or expression statement; none is an assignment operator.

### Evaluation, imports, derivations, purity

| Topic | Lookup |
|---|---|
| Laziness | Nix uses call-by-need: a binding/list element/attribute is evaluated only when demanded, then shared. A set can be constructed without evaluating every value; `builtins.deepSeq` forces a whole value before returning another. |
| `import path` | Reads and evaluates a Nix file; the result may be any Nix value, commonly a function (`import ./module.nix args`) or set. Relative paths resolve relative to the importing file. `import <nixpkgs>` depends on `NIX_PATH`; flake code should use the locked `inputs.nixpkgs` instead. |
| Derivation | A derivation is a lazy recipe/value (usually from `pkgs.stdenv.mkDerivation`); evaluation creates a `.drv` plan, while realization (`nix build`, a system switch, or a dependency demand) executes it and produces store paths. A derivation is an attr set with `type = "derivation"`. |
| Evaluation vs build | Evaluation computes the expression/output graph and may fetch/evaluate source inputs; realization builds derivations; activation performs system/home side effects. `nix eval` usually does not realize derivations, but import-from-derivation can build a generator during evaluation (this repository avoids it, see below); `nix build` does not activate. |
| Purity | Flake evaluation is locked and normally pure: undeclared filesystem/network/environment dependencies are rejected or ignored. `--impure` permits ambient values such as `NIX_PATH` and environment variables. `builtins.pathExists` can inspect declared/local paths; a path source can be copied into the store, while `mkOutOfStoreSymlink` intentionally keeps a live filesystem path. |
| String vs path | A path literal carries source-location semantics and is eligible for store copying; a string containing `/home/black/experimental/...` is only text. Convert deliberately with `toString`/`builtins.toPath` where supported. |
| Module file vs module value | `./x.nix` is a path value; `imports = [ ./x.nix ]` asks the module system to import it. A module value can instead be `{ config, lib, ... }: { ... }`. |

## 2. Flakes and command-line lookup

### Flake reference and output selection

| Form | Interpretation |
|---|---|
| `path:/home/black/experimental` | Explicit local flake URI; avoids ambiguity with a bare path. |
| `path:/home/black/experimental#nixosConfigurations.desktop` | URI plus `#` attribute selector. Quote selectors containing `@`, spaces, or shell metacharacters. |
| `github:owner/repo` / `github:owner/repo/ref` | GitHub shorthand; `ref` can be branch, tag, or revision. A branch is locked to its current revision and moves only with `nix flake update`. |
| `#attr` | Output selector, e.g. `'path:/home/black/experimental#hjemConfigurations."black@imac"'`. |

Outputs of this repository:

| Output | Contents |
|---|---|
| `nixosConfigurations.<name>` | one per deployment whose host is `managed = "nixos"` |
| `hjemConfigurations."<user>@<name>"` | one per standalone user; the `{ manifest; packages; }` value `hjem standalone switch` reads |
| `wants."<user>@<name>"` | the same standalone user's typed wants; empty for a disabled user, not a fulfilment check |
| `modules.{nixos,hjem}` | the discovered NixOS and Hjem module registries |
| `checks.<platform>.*` | `nixos-<name>`, `home-<user>@<name>`, `config`, and `framework-*` (see Checks in section 4) |
| `packages.<system>.{hjem,agenix}` | operator tools at the locked revisions (`agenix` only with secrets enabled) |
| `formatter.<system>` | Alejandra |
| `agenix-rekey` | read by the agenix CLI; only with secrets enabled |

`framework/flake-module.nix` is imported directly by the root flake.
`nix flake check` may report `hjemConfigurations` and `wants` as unknown
outputs; Hjem consumes the former and operators can inspect the latter.

### Evaluation, realization, activation

| Stage | What happens | Commands here |
|---|---|---|
| Evaluation | Parse and evaluate the flake and the selected output; type, option and assertion errors appear here. | `nix eval`, `nix flake check --no-build` |
| Realization | Build derivations into `/nix/store`; nothing is switched. | `nix build`, `nix flake check` |
| Activation | Change a running system or a home directory. | `nixos-rebuild switch`, `hjem standalone switch` |

Evaluation never builds anything here: no module reads a generated file back.
`--option allow-import-from-derivation false` proves it and is part of the
check command.

### Commands

```sh
F='path:/home/black/experimental'

# everything, for every platform, evaluation only
nix flake check --no-build --all-systems --no-update-lock-file --option allow-import-from-derivation false "$F"

# one deployment
nix build --no-link "$F#checks.x86_64-linux.nixos-desktop"

# update the root lock (inside the checkout)
nix flake update                      # or one input: nix flake update nixpkgs

# what the enabled users want and who asked for it
nix eval --json "$F#nixosConfigurations.desktop.config.sysMod.wanted"

# a standalone user's wants, if that deployment exists
nix eval --json "$F#"'wants."<user>@<name>"'

# a generated user file
nix eval --raw "$F#nixosConfigurations.desktop.config.hjem.users.black.xdg.config.files.\"hypr/hyprland.lua\".text"

# activation
sudo nixos-rebuild switch --flake "$F#desktop"
nix run "$F#hjem" -- standalone switch --flake "$F" --flake-attr 'hjemConfigurations."<user>@<name>"'
```

| Flag | Effect |
|---|---|
| `--no-build` | Evaluate check derivations without building them. |
| `--all-systems` | Also evaluate checks of platforms other than the current one. |
| `--no-update-lock-file` | Refuse lock-file changes; use it to prove the committed lock is complete. |
| `--no-link` | Build without creating a `result` symlink. |

## 3. Module-system notes

### Which module sees what

| Scope | Arguments | Files |
|---|---|---|
| flake-parts module | `config`, `lib`, `inputs`, `self`; `pkgs` only inside `perSystem` | `flake.nix`, `framework/flake-module.nix` |
| NixOS module | `config`, `lib`, `pkgs`, `facts`, `framework`, root `inputs`, plus `framework.moduleArgs` | hostConf, `framework/system/**`, `framework/adapters/nixos*.nix` |
| Hjem user module | `config`, `lib`, `pkgs`, `hjem-lib`, `name`, `facts`, root `inputs`, `framework`, `secretsDirectory`, plus `framework.moduleArgs` | `framework/home/*.nix`, `users/<user>`, `hosts/<host>/users/<user>.nix` |

Portable Hjem modules do not use the `osConfig` or NixOS-only options that
upstream Hjem adds on NixOS. Both paths receive the same resolved `facts` as a
special argument; only NixOS may supply a non-null `secretsDirectory`.

Both delivery paths use the root `nixpkgs` with `framework.overlays` and
`framework.nixpkgsConfig` applied. Hjem users inside NixOS get the system's
`pkgs`; standalone users get one set per platform.

### Traps found in this repository

| Trap | Consequence | What the code does instead |
|---|---|---|
| `lib.mkIf false { some.option = …; }` where `some.option` is not declared | "option does not exist", even though the condition is false | Unavailable modules are excluded from `imports`, e.g. the agenix provider when no backend is configured |
| One module sets `hjem.extraModules` and reads `config.hjem.users` | The user set is silently empty: Hjem builds the type of `users` from `extraModules` | `hjem-register.nix` registers, `nixos-users.nix` reads |
| `lib.optional cond x` or `map f (attrNames …)` in a definition set, with `cond` derived from the user layer | Forced while definitions are collected: recursion, or an empty result | `lib.mkIf`, or the value of an option |
| `mkIf false` on an attribute of a freeform set (flake outputs) | The attribute exists and throws when touched | `lib.optionalAttrs` |
| `builtins.readFile` of a `pkgs.formats` output | A build during evaluation; fails for a foreign platform | `source = format.generate …` |
| `types.lines` with several definitions of equal priority | Order follows module order, which is not stable | Named sections with an explicit `order` |
| `nixpkgs.legacyPackages.<system>` for users outside NixOS | Overlays and nixpkgs `config` reach NixOS systems but not standalone users | `fleet.nix` builds one package set per platform with `framework.overlays` and `framework.nixpkgsConfig` |
| An input that does not follow the root's `nixpkgs` | That input can use another nixpkgs while everything else looks unchanged | The `config` check resolves every reachable `nixpkgs` edge in `flake.lock` and reports a mismatch as `different at: <input paths>` |
| `framework.deployments = { }` | Check platforms come from `systems`, which defaults to the fleet's platforms, so an empty inventory would run no check at all, `checks.config` included, and still pass | The flake module rejects it (`framework.deployments is empty. Add at least one host to deployments.nix`) |
| `systems` forced to a list without a deployment's platform (`lib.mkForce [ ]`, or another architecture only) | That host's checks never run, and `nix flake check` still reports success | The flake module rejects it (`systems must include every deployment platform (missing: …)`); additional platforms are allowed |

## 4. This repository: graph and data flow

### Inputs

The root `flake.nix` declares every dependency. Deployments, operator tools
and framework checks use the same lock.

| Input | Reference | Used for |
|---|---|---|
| `nixpkgs` | `github:NixOS/nixpkgs/nixos-26.05` | every host and user; a branch, so `nix flake update nixpkgs` moves all of them |
| `nixpkgs-unstable` | `github:NixOS/nixpkgs/nixos-unstable` | single packages as `pkgs.unstable.<name>`, through `overlays/unstable.nix`; never a whole host |
| `flake-parts` | `github:hercules-ci/flake-parts` | assembles the root flake outputs and per-platform checks |
| `hjem` | `github:feel-co/hjem` | user layer on NixOS (module) and elsewhere (`hjem standalone`) |
| `nvf` | `github:NotAShelf/nvf` | `framework/home/nvf.nix` |
| `agenix`, `agenix-rekey` | `github:ryantm/agenix`, `github:oddlama/agenix-rekey` | secrets provider, imported only when `framework.secrets` is set |

The `config` check follows each reachable node's `nixpkgs` edge to its
lock-local node ID. Direct references are node IDs; `follows` paths are
resolved from the root. Each edge must land on the same node as the root's
`nixpkgs` edge. The separate `nixpkgs-unstable` input remains available for
individual packages through the overlay.

### Options of the framework flake module

Set under `framework` in the root `flake.nix`; this repository sets `root`,
`deployments` and `overlays`.

| Option | Type | Default | Meaning |
|---|---|---|---|
| `root` | path | none (required) | directory containing `hosts/` and `users/` |
| `deployments` | the inventory schema (`framework/lib/inventory.nix`) | `{ }` | which users run on which host; here `import ./deployments.nix`. An empty inventory is rejected (see Traps in section 3) |
| `overlays` | list of overlays | `[ ]` | nixpkgs overlays for NixOS systems and standalone users; here `overlays/unstable.nix` |
| `nixpkgsConfig` | attribute set | `{ }` | nixpkgs `config` (for example `allowUnfree = true`), applied on both delivery paths |
| `moduleArgs` | attribute set | `{ }` | extra arguments for hostConf, userConf and every other module; reserved names such as `inputs`, `pkgs`, `facts`, `framework`, `secretsDirectory`, `osConfig`, `name` and `hjem-lib` are rejected |
| `frameworkChecks` | bool | `true` | also run the framework's checks against this flake's lock as `checks.<system>."framework-*"` |
| `secrets` | null or `{ directory; masterIdentities; extraEncryptionPubkeys; }` | `null` | enables the agenix provider on every NixOS host; leave null until a master identity exists |

There is no separate nixpkgs selector. Both delivery paths use the root
`nixpkgs` input; the `config` check verifies node identity, not content
equality. The flake's `systems` defaults to the fleet's platforms; a list
that omits one of them is rejected.

### Accounts

`users/<user>/account.nix` is plain data, typed by `framework/lib/accounts.nix`
for every deployment that lists the user. Accounts are created only on NixOS
hosts: there the fleet builder turns the file into `sysMod.accounts.<user>`
definitions. On standalone hosts the file is checked but the distribution's
logins are left untouched. The host's own block, `sysMod.accounts.<user>`
in `hosts/<host>/default.nix`, has the same fields plus `groups`.

| Field | Type, default | Meaning | Where |
|---|---|---|---|
| `description` | string, `""` | full name or purpose | account file; a host may override |
| `uid` | positive integer or null, `null` | fixed user id; the shared default, so files keep their owner across hosts unless a host overrides it | account file; a host may override (another uid evaluates) |
| `shell` | `"bash"`, `"fish"` or `"zsh"`; `"bash"` | login shell; `bash` installs `bashInteractive`, whose package name `bash-interactive` counts as `bash` when identities are compared (`framework/lib/accounts.nix`); `fish` and `zsh` also enable `programs.<shell>` | account file; a host may override |
| `authorizedKeys` | list of strings, `[ ]` | SSH public keys allowed to log in | account file; a host adds its own |
| `hashedPassword` | string or null, `null` | password hash; readable in the store, so throwaway hosts only | account file or host |
| `hashedPasswordFile` | string or null, `null` | runtime path of a file holding the hash, for example a secret | account file or host |
| `groups` | list of strings, `[ ]` | supplementary groups on this host | host only |

Single values from the account file are defaults that the host's own value
replaces; lists add up. `groups`, `services` or any other unknown field in an
account file is rejected, and the error names the file and the field. The
typed account data accepts both `hashedPassword` and `hashedPasswordFile`;
only the NixOS accounts module (`framework/system/nixos/accounts.nix`) asserts
that the account a host ends up with does not set both. A host may declare
accounts for names without a `users/` directory. Once a host declares any
account, `users.mutableUsers` defaults to `false`.

### From inventory to outputs

1. `deployments.nix` names a deployment, its host directory and its users.
2. `framework/lib/facts.nix` turns `hosts/<host>/facts.nix` plus an optional
   `facter.json` into one typed value. Hand-written facts win; `null` means
   unknown.
3. `framework/lib/fleet.nix` validates names and files and types the account
   file of every listed user, then builds what `facts.managed` asks for:
   - `nixos`: `modules.nixos` + hostConf + the package policy, the listed
     users' accounts as `sysMod.accounts.<user>` definitions, and, if the
     deployment has users, `modules.hjem` and each user's modules registered
     with NixOS Hjem;
   - `standalone`: no system evaluation. `framework/standalone.nix`
     evaluates Hjem's common user module, the same `modules.hjem` registry
     and user modules. It uses one package set per platform under the same
     policy. The fleet exports the native manifest and packages as
     `hjemConfigurations` and the user's plain typed wants separately.
4. NixOS merges enabled users' wants as `sysMod.wanted.<kind>.<name> =
   { sources; parameters; }`. The merger checks facts and reports secrets
   wanted without a backend. Providers enable or check native NixOS options
   for other wants. Required misses assert; optional misses warn.
   Standalone does not merge users or check fulfilment. Evaluating one
   user's `hjemConfigurations` entry warns if they have any wants.
5. Each deployable thing becomes a check for its own platform.

### Checks

| Check | Defined in | What it covers |
|---|---|---|
| `nixos-<name>` | `framework/lib/fleet.nix` | the system toplevel of a NixOS deployment |
| `home-<user>@<name>` | `framework/lib/fleet.nix` | one standalone user's files and packages |
| `config` | `checks.nix` | the real configuration: every reachable `nixpkgs` input resolves to the root's `nixpkgs` node; `black` has the same account identity on all hosts, with groups set by the host; the unstable overlay reaches every system; the server stays headless; the session reaches the workstation only; no NixOS assertion fails |
| `framework-<check>` | `framework/checks/default.nix` | synthetic fleet and unit checks against the root lock: facts, sections, individual home modules, fleet deployments, secrets, account validation and package policy |
| `framework-flake-inventory` | `framework/checks/default.nix` | refuses an empty inventory and a `systems` list that drops a deployment's platform; a standalone host without users still contributes its platform |
| `framework-fleet-refusal` | `framework/checks/default.nix` | refuses an ungated compositor want on a headless NixOS host, a missing account and a system that contradicts the resolved host name; disabling Hjem does not waive a NixOS account |
| `framework-wants-merge`, `framework-every-kind-has-provider` | `framework/checks/default.nix` | merges enabled users' wants with provenance, refuses conflicting parameters and checks each supported kind against effective NixOS outputs (wanted facts are checked by the merger) |
| `framework-standalone-manifest` | `framework/checks/default.nix` | parity between NixOS and standalone Hjem, standalone session environment, and the pinned Hjem manifest schema |

The deployment checks build the system toplevel or realize the standalone
user's files and packages. Evaluating a deployment check runs its
assertions. `config` and the framework's condition checks use `mkCheck`
(`framework/lib/check.nix`), which names any condition that fails during
evaluation. `fleet-secret-decrypts` needs a
build to prove the rekeyed fixture secret decrypts with the fixture host key.
`standalone-manifest` builds to validate the JSON against Hjem's CUE schema
and check realized file contents.

### Where things live

| Path | Holds |
|---|---|
| `framework/lib/capabilities.nix` | the table of capability kinds used by the wants type and the NixOS merger |
| `framework/lib/{contract,facts,inventory,accounts,typed,check,fleet,sections,modules}.nix` | types, pure logic, the builder and the check helper |
| `framework/home/` | one module per program: mechanism only |
| `framework/system/common/` | base system modules for NixOS |
| `framework/system/nixos/` | NixOS modules; `desktop.nix`, `audio.nix`, `pam.nix` are capability providers; `accounts.nix` turns `sysMod.accounts` into users |
| `framework/system/wants.nix` | read-only NixOS wanted set, merge and fact checks |
| `framework/system/optional/` | providers enabled by a flake setting (`agenix.nix`) |
| `framework/adapters/` | NixOS/Hjem registration and account wiring |
| `framework/standalone.nix` | native Hjem user evaluation and version 3 manifest conversion |
| `framework/checks/` | unit checks and the synthetic fleet |
| `users/black/` | `account.nix` (black's identity, the default on every host), `cli.nix` (every host), `development.nix`, `desktop.nix`, `nvim.nix` (gated on `facts.kind`), plus Hyprland and Quickshell sources |
| `hosts/common/` | hardware and values shared by the two reference hosts, including their decisions about black's account (groups, guest password) |
| `hosts/<host>/` | facts, optional report, hostConf, optional per-user override |
| `flake.nix`, `flake.lock` | root input declarations and pins; `framework` settings: root, inventory, overlays |
| `checks.nix` | the `config` check, including the root nixpkgs graph guard |
| `overlays/unstable.nix` | `pkgs.unstable.<name>` from the `nixpkgs-unstable` input |
| `docs/spec.md` | the architecture spec |

### Generated user files

`xdg.config.files` keys are relative to the user's XDG config directory;
`files` keys are relative to the home directory. The same native Hjem options
apply on NixOS and standalone; standalone writes a sorted
`environment.d/60-home.conf` when `environment.sessionVariables` is nonempty.

| Kind | Mechanism | Examples |
|---|---|---|
| Structured | `settings` typed by `pkgs.formats`, written with `format.generate` | git, gh, direnv, yazi, fuzzel, mako |
| Assembled text | named `sections` with `order` (500 before, 1000 default, 1500 after), replaceable or disabled by name | `config.fish`, `hyprland.lua`, `DesktopPolicy.qml` |
| Sources | paths handed through unchanged | Hyprland fragments, Quickshell trees |

`hyprland.lua` sections, in order: `settings` (`hl.config` from
`homeMod.hyprland.settings`), `sources` (inlined fragments), `policy` (the
floating-toggle chord, if set), `startup`.

## 5. Further reference

- [Vimjoyer Nix index](https://www.vimjoyer.com/nix): compact examples for flakes, flake-parts, shells, and dendritic module layouts; examples here are adapted only as cross-reference, while repository paths and behavior above are independently verified.
