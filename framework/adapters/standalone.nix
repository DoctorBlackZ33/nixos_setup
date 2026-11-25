# Transitional manual-host reconciliation around native Hjem configurations.
{ lib, framework }:
# Reconcile across the host, then narrow the verdict to this user: a request
# made only by another user does not block them.
{ facts, provides, requests, user, profile }:
let
  verdict = (framework.reconcile.reconcile {
    host = facts.name;
    inherit requests provides facts;
  }).forSources [ "user ${user}" ];
in
{
  inherit verdict;
  inherit (profile) closure;
  configuration =
    if verdict.errors != [ ] then
      throw (framework.reconcile.report facts.name verdict.errors)
    else
      lib.foldr lib.warn profile.configuration verdict.warnings;
}
