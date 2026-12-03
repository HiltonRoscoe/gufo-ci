# gufo-ci

Shared CI/CD for the `gufo-*` ontology family: five reusable workflows that every family repository calls from thin per-repo workflow files. Private repository; access policy must be set to "Accessible from repositories owned by user.

## The family standard

- **The gate is the repository's own `./mvnw test`.** CI never re-implements it (zero drift between local and CI).
- **Pins** Each repository's `ci/upstream.lock` names every upstream: `gufo-coverage` and `gufo-harness` are Maven-installed from the pinned ref; every other pinned repo is checked out and bridged into the sibling position. Refs are tags or SHAs.
- **Cascades.** A green merge to `main` in an upstream repository dispatches `dep-updated` to its direct dependents (deps.yaml). A dependent bumps its pin and opens an auto-merge PR. Red gate: the bump PR stays open with a failing check — the diff is held ready. Transitivity composes through the merges themselves.
- **Releases only from green gates.** A `v*` tag runs the full gate on exactly the tagged commit; a GitHub Release is created only if the gate is green. Optional `ci/publish.ps1` writes the published tree to `release/published/` (e.g. `PublicationTransform` output); otherwise `ontology/` is attached as-is.
- **Copyright policy per repository** (`ci/policy.properties`): `iso` — no PDFs may be committed (PDF guard enforced in the gate), quotes stripped at publication; `w3c` — PDFs allowed in `references/`, guard off; `original` — no source text; `none`.

## Workflows

| Workflow | Called from | Purpose |
|---|---|---|
| gate.yml | every repo's `.github/workflows/gate.yml` | fetch pinned upstreams, bridge siblings, install coverage + harness, `./mvnw test`, PDF guard, coverage summary |
| notify.yml | the gate caller's `notify` job (default-branch pushes only) | dispatch `dep-updated` to direct dependents |
| cascade.yml | every repo's `.github/workflows/cascade.yml` (repository_dispatch) | bump the pin, open an auto-merge PR |
| release.yml | every repo's `.github/workflows/release.yml` (v* tags) | gate on the tag, then create the Release |
| pages.yml | every repo's `.github/workflows/pages.yml` (after the gate job succeeds on the default branch) | render `ci/viz.json` with pinned gufo-viz and deploy the HTML when a private Pages site already exists |

Required check name on `main` is `gate / gate` (caller job id + this repo's job name) — keep both ids stable.

## Diagram pages

`pages.yml` runs only from a caller. It checks out the ontology commit, and when `ci/viz.json` is present it builds the pinned `gufo-viz` commit and renders one self-contained `index.html`. If that command exits 0 and leaves `site/index.html` unwritten, the job stays green and uploads nothing, the same as a missing `ci/viz.json`. The file lists T-box modules. Coverage, clauses, glossaries, and A-boxes stay out of that file. There is no `--strict`: mapping warnings are the limitations panel.

Deployment is separate from rendering, and it runs only when `site/index.html` was written. The job asks the Pages API about this repository. No site, or no permission to read one: the run stays green and keeps the HTML as the `gufo-viz-site` artifact. A site whose `public` field is true is left untouched, so a diagram is not published on the open internet. A site with `public: false` receives `index.html`. This workflow does not create or enable a Pages site.

`gufo-viz` is not an entry in `deps.yaml` or `ci/upstream.lock`. The renderer SHA is the `viz-ref` default in `pages.yml`. A red pages run does not fail `gate / gate`.

## Sibling bridging

`actions/checkout` cannot place repositories outside `$GITHUB_WORKSPACE`, but the gate tests resolve siblings via `PROJECT_ROOT/../gufo-<name>`. gate.yml therefore fetches each pinned spec-level upstream into `upstream/<name>` and symlinks it into the sibling position. The runner layout `/home/runner/work/<repo>/<repo>` mirrors local development, and Java file access follows symlinks, so the tests resolve unchanged. The symlink left outside the workspace is dangling after post-job cleanup — harmless on ephemeral hosted runners.

## Local parity

Every family repository has `ci/sync-deps.ps1`: it clones missing siblings at their pins and reports drift between sibling checkouts and the pins. `-Force` updates siblings to the pins. `.\ci\gate.ps1` remains the local gate — identical to what CI runs.

## Lint

`node scripts/lint-deps.mjs` checks deps.yaml for cycles and cross-checks it against sibling `ci/upstream.lock` files.
