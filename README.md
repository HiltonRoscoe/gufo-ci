# gufo-ci

Shared CI/CD for the `gufo-*` ontology family: six reusable workflows that every family repository calls from thin per-repo workflow files. This repository is public. Diagrams of the callers and each workflow are in [docs/actions.md](docs/actions.md).

## The family standard

- **The gate is the repository's own `./mvnw test`.** CI never re-implements it (zero drift between local and CI).
- **Pins** Each repository's `ci/upstream.lock` names every upstream: `gufo-coverage` and `gufo-harness` are Maven-installed from the pinned ref; every other pinned repo is checked out and bridged into the sibling position. Refs are tags or SHAs.
- **Cascades & skill sync.** A green merge to `main` in an upstream repository dispatches `dep-updated` to its direct dependents (`deps.yaml`).
  - **SHA-pinned dependents:** `cascade.yml` bumps `ci/upstream.lock`, syncs canonical `skills/` from `HiltonRoscoe/gufo-spec-archetype`, and opens an auto-merge PR (`dep-bump/<dep>-<short>`). If `gate / gate` fails, `gate.yml` labels the PR `gate-red` + `agent-remediate` and posts an idempotent structured failure report (and removes those labels once green).
  - **Floating-branch (`main`) dependents:** `cascade.yml` preserves the floating ref in `ci/upstream.lock` and runs the gate directly against `<dep>@<sha>`. Green runs exit silently with zero PR noise; red runs sync canonical `skills/` onto `remediate/<dep>-<short>` and open a labeled `gate-red` + `agent-remediate` PR (or Issue if `skills/` is already current) carrying the structured failure report.
- **Releases only from green gates.** A merge to `main` runs the full gate on that commit. When the gate is green and the tree has `ontology/**/*.ttl`, the workflow pushes one lightweight tag `vYYYY.MM.DD.N` (the merge commit's UTC committer date, `N` a same-day counter) and publishes `ontology.zip` (Turtle, RDF/XML from Apache Jena riot 4.10.0, and an OASIS XML catalog). A repository with no Turtle ontology succeeds and publishes nothing. A red gate does not tag. The same job copies each `https://hiltonroscoe.com/ns/` ontology into `HiltonRoscoe/CommonDataFormats`, the GitHub Pages site for hiltonroscoe.com: that release's RDF/XML at the version IRI path, the current RDF/XML of the primary ontology at the sibling `.rdf` file Pages serves as `application/rdf+xml`, and a short `index.html` for that primary ontology. A non-empty fragment is a path segment of the version IRI, so `#alignment` is `<document>/YYYY-MM-DD/alignment` and a bare `#` stays `<document>/YYYY-MM-DD`. A pinned import in the catalog uses that pin's version IRI. Imported ontologies are not copied into the zip. Callers use `@main`. A full SHA on a uses line is an explicit freeze, and that line says why. The `v1` tag stays at `ee7df29711e9174eec378369aa680bbc3cfafdea` and is not the floating ref.
- **Copyright policy per repository** (`ci/policy.properties`): `iso` — no PDFs may be committed (PDF guard enforced in the gate), quotes stripped at publication; `w3c` — PDFs allowed in `references/`, guard off; `original` — no source text; `none`.

## Workflows

| Workflow | Called from | Purpose |
|---|---|---|
| gate.yml | every repo's `.github/workflows/gate.yml` | fetch upstreams, bridge siblings, install coverage + harness, `./mvnw test`, structured failure report + `gate-red`/`agent-remediate` PR labeling, PDF guard, coverage summary |
| notify.yml | the gate caller's `notify` job (main pushes only) | dispatch `dep-updated` to direct dependents |
| cascade.yml | every repo's `.github/workflows/cascade.yml` (repository_dispatch) | dual-mode cascade (bump SHA + sync skills PR, or test floating `main` + remediate on red) |
| remediate-sweep.yml | manual `workflow_dispatch` on `gufo-ci` | wave-controlled org-wide `dep-updated` dispatch with `dry_run`, `wave_size`, `offset`, and `repos` filter |
| release.yml | every repo's `.github/workflows/release.yml` (push to main) | gate the merge, then tag `vYYYY.MM.DD.N`, publish `ontology.zip`, and copy RDF/XML to hiltonroscoe.com |
| eventb.yml | a repo that opts in, from `.github/workflows/eventb.yml` and from the release caller’s `rodin-save` job | prove with Rodin; attach the save to the CalVer release only when that job sets `attach` |
| pages.yml | every repo's `.github/workflows/pages.yml` (after the gate job succeeds on the default branch) | render `ci/viz.json` with pinned gufo-viz and deploy the HTML when a Pages site already exists |

Required check name on `main` is `gate / gate` (caller job id + this repo's job name) — keep both ids stable.

## Diagram pages

`pages.yml` runs only from a caller. It checks out the ontology commit, and when `ci/viz.json` is present it builds the pinned `gufo-viz` commit and renders one self-contained `index.html`. If that command exits 0 and leaves `site/index.html` unwritten, the job stays green and uploads nothing, the same as a missing `ci/viz.json`. The file lists T-box modules. Coverage, clauses, glossaries, and A-boxes stay out of that file. There is no `--strict`: mapping warnings are the limitations panel.

Deployment is separate from rendering, and it runs only when `site/index.html` was written. The job asks the Pages API about this repository. No site, or no permission to read one: the run stays green and keeps the HTML as the `gufo-viz-site` artifact. A site that answers HTTP 200 receives `index.html`. This workflow does not create or enable a Pages site.

`gufo-viz` is not an entry in `deps.yaml` or `ci/upstream.lock`. The renderer SHA is the `viz-ref` default in `pages.yml`. A red pages run does not fail `gate / gate`.

## Sibling bridging

`actions/checkout` cannot place repositories outside `$GITHUB_WORKSPACE`, but the gate tests resolve siblings via `PROJECT_ROOT/../gufo-<name>`. gate.yml therefore fetches each pinned spec-level upstream into `upstream/<name>` and symlinks it into the sibling position. The runner layout `/home/runner/work/<repo>/<repo>` mirrors local development, and Java file access follows symlinks, so the tests resolve unchanged. The symlink left outside the workspace is dangling after post-job cleanup — harmless on ephemeral hosted runners.

## Local parity

Every family repository has `ci/sync-deps.ps1`: it clones missing siblings at their pins and reports drift between sibling checkouts and the pins. `-Force` updates siblings to the pins. `.\ci\gate.ps1` remains the local gate — identical to what CI runs.

## Sync & lint

- `pwsh -NoProfile -File scripts/sync-deps.ps1` regenerates `deps.yaml` from every non-archived `HiltonRoscoe/gufo-*` repository's `ci/upstream.lock` and verifies acyclicity.
- `pwsh -NoProfile -File scripts/sync-skills.ps1 -Target skills -Ref main` syncs canonical skills from `HiltonRoscoe/gufo-spec-archetype`.
- `pwsh -NoProfile -File scripts/format-gate-failure.ps1 -LogPath <gate-output.log>` extracts an agent-ready remediation report from a failing Maven gate run.
- `pwsh -NoProfile -File scripts/bump-lock.ps1 -LockPath ci/upstream.lock -Dependency <dep> -Ref <sha>` updates one pin in `ci/upstream.lock`.
- `node scripts/lint-deps.mjs` checks `deps.yaml` for cycles and cross-checks it against local sibling `ci/upstream.lock` files.
