# Selector repair

When a literal `ui.tap`, `ui.readText`, or `ui.waitFor` finder times out with
no matches, Fanny may attach a deterministic `selectorRepair` suggestion to the
failed step (see [Flow reference · Evidence](reference.md#evidence)).

<p align="center">
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/images/selector-repair.png?v=1.10.0" alt="Selector repair on a failed step" width="280" />
</p>

The step detail view (both in the live HUD step sheet and in **View results**)
surfaces that suggestion in plain language (for example
`Use doneButton instead of doneBtn`) and offers **Apply & rerun** (primary),
**Apply only**, and **Copy patch** when an RFC 6902 patch is attached. Both
apply actions use the guarded RFC 6902 patch — or a direct finder replace when
no patch is attached — on an **in-memory session copy** of the flow. Asset JSON
on disk is never modified. The patched flow is tracked like a Paste override
(`Repaired in this session`) so a later full rerun or catalog open picks it up
for the rest of the session.
