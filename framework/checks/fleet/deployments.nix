# Synthetic fleet: NixOS workstations and servers and a standalone workstation.
# Keep specialized and invalid hosts separate from the regular deployments.
{
  valid = {
    sec-1 = { users = [ "dave" ]; };
    ws-1 = { users = [ "alice" "bob" ]; };
    srv-1 = { };
    srv-arm = { users = [ "alice" ]; };
    sa-ws = { users = [ "alice" ]; };
  };

  specialized = {
    ws-2 = { users = [ "alice" ]; };
    ws-3 = { };
    srv-2 = { users = [ "bob" "lena" ]; };
  };

  invalid = {
    # carol wants a compositor regardless of the host; servers stay headless.
    nixos-server = {
      host = "srv-1";
      users = [ "carol" ];
    };

    # erin has a user configuration but no account file.
    no-account = {
      host = "srv-1";
      users = [ "erin" ];
    };
    disabled-no-account = {
      host = "srv-no-account-off";
      users = [ "erin" ];
    };

    # Two users cannot both be the reader of one secret, even at equal modes.
    shared-secret = {
      host = "sec-1";
      users = [ "dave" "dana" ];
    };

    identity-mismatch = { host = "bad-name"; };
    standalone-system = { host = "sa-system"; users = [ "bob" ]; };

    # Account files that overstep or are misspelled, on a host with a system
    # and on one without.
    account-groups = {
      host = "srv-1";
      users = [ "judy" ];
    };
    account-typo = {
      host = "srv-1";
      users = [ "kent" ];
    };
    account-typo-standalone = {
      host = "sa-ws";
      users = [ "kent" ];
    };

    # Known fields with wrong types must be forced on every delivery path.
    account-uid-nixos = { host = "srv-1"; users = [ "mira" ]; };
    account-uid-standalone = { host = "sa-ws"; users = [ "mira" ]; };
    account-description-nixos = { host = "srv-1"; users = [ "nick" ]; };
    account-description-standalone = { host = "sa-ws"; users = [ "nick" ]; };
  };

  edge = {
    # carol is switched off in that host's configuration.
    disabled-user = {
      host = "srv-off";
      users = [ "carol" ];
    };
    disabled-standalone = {
      host = "sa-ws";
      users = [ "carol" ];
    };
    facts-override = { host = "bad-facts"; };
  };
}
