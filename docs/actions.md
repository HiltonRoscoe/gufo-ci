# HiltonRoscoe gUFO Actions

Checked 9 December 2026 against `main` at `d7425e77c2c6b3b9fb08fcd2b42f97aa06fc41ea` (8 December 2026, 3:02 PM ET) and the thin callers on `gufo-markup`, `gufo-xml1.0`, `gufo-serialization31`, and `gufo-spec-archetype`. The lightweight tag `v1` points at `ee7df29711e9174eec378369aa680bbc3cfafdea`.

`gufo-ci` is the shared workflow repository. Its six files under `.github/workflows/` run only when a caller uses `workflow_call`. A push to `gufo-ci` itself does not gate, release, or cascade. Each ontology repository keeps a short caller. The ref after `@` is what that caller runs. This repository is public, so a caller does not need an extra access setting.

## How a caller chooses the ref

Gate, notify, and cascade callers that say `@v1` run the tag `ee7df297`. That tag stays there. Release, pages, and Event-B callers name a full SHA. A change on `main` reaches a caller when the ref on that uses line changes.

A uses line of `HiltonRoscoe/gufo-ci/.github/workflows/gate.yml@main` reads `gate.yml` from the tip of `main` when the caller starts. The same form works for notify, cascade, release, eventb, and pages. A merge to `main` waits for the next run of each caller that names `@main`. It does not start those runs by itself. Callers in the family do not name `@main` today.

`release.yml` calls `gate.yml` in this repository at the same ref the caller used. A release caller on a SHA therefore gates with that SHA, even when the standalone gate caller says `@v1`. The two copies match when both lines name the same ref.

`viz-ref` is a commit inside `pages.yml`, separate from the workflow ref. The default is `e513386381aa7a6e761cb768ddf425cdbeee83b7`. No caller passes another SHA, so each pages run uses the default baked into the pinned `pages.yml`.

The required check on `main` is `gate / gate` (the caller job id, then the shared job id). Event-B reports as `eventb / rodin`. A pages result is separate from the gate.

## How a repository calls the shared workflows

Every family repository has three callers. Two more are opt-in.

| Caller in the ontology repo | Listens for | Calls |
|---|---|---|
| `.github/workflows/gate.yml` | pull request (any base), push to the named branch `main`, manual dispatch | `gate.yml`, then `notify.yml` after a green push to `main` |
| `.github/workflows/cascade.yml` | `repository_dispatch` of type `dep-updated` | `cascade.yml` |
| `.github/workflows/release.yml` | push to `main` | `release.yml`, and on Event-B repositories a second job `rodin-save` that calls `eventb.yml` |
| `.github/workflows/eventb.yml` | pull request, push to `main`, manual dispatch | `eventb.yml` with attach left off |
| `.github/workflows/pages.yml` | the workflow named `gate` completed, and manual dispatch | `pages.yml` |

`gufo-spec-archetype` copies the thin gate, cascade, release, and pages callers into a new specification. Event-B is a file the specification adds when it has Camille sources. `gufo-markup` has gate, cascade, and release. `gufo-xml1.0` adds `eventb.yml`. Pages callers live on the repositories that publish a diagram, including the archetype.

```mermaid
flowchart LR
  subgraph repo [gufo-* repository]
    gateCaller["caller gate.yml"]
    cascadeCaller["caller cascade.yml"]
    releaseCaller["caller release.yml"]
    eventbCaller["caller eventb.yml"]
    pagesCaller["caller pages.yml"]
  end
  subgraph ci [HiltonRoscoe/gufo-ci]
    gate["gate.yml"]
    notify["notify.yml"]
    cascade["cascade.yml"]
    release["release.yml"]
    eventb["eventb.yml"]
    pages["pages.yml"]
  end
  gateCaller -->|"pull request, push, dispatch"| gate
  gateCaller -->|"green push to main"| notify
  cascadeCaller -->|"dep-updated"| cascade
  releaseCaller -->|"push to main"| release
  releaseCaller -->|"rodin-save, when opted in"| eventb
  eventbCaller -->|"pull request, push, dispatch"| eventb
  pagesCaller -->|"gate succeeded on the default branch"| pages
  release -->|"same pin"| gate
  notify -->|"repository_dispatch"| cascadeCaller
  pages -->|"render"| viz["gufo-viz"]
```

## What a push to main starts

A merge, squash, or rebase onto `main` starts two caller workflows at once. The gate workflow proves the commit and, when it is green, notifies dependents. The release workflow proves that same commit again, using the gate file that ships in the release pin, and then tags. Pages watches the caller named `gate`. The gate job inside release is its own workflow run, and pages stays tied to the caller.

The Maven test on that push is the redundant part, once every change lands through a pull request. The pull request already ran `gate / gate` on the PR head. Release then runs `gate.yml` again on the commit that landed, and withholds the tag when that run is red. The standalone push runs the same test a third time on that commit. The two copies match when the gate caller and the release caller pin the same `gufo-ci` commit. Many gate callers still say `@v1` (`ee7df297`), and release callers pin a later SHA, so the two runs can be different copies of the same file.

The push trigger stays because notify and pages hang on that workflow run. Notify is a second job in the caller `gate.yml`, and its condition is a push, which is what dispatches `dep-updated`. Pages listens for the workflow named `gate` to finish, and deploys when that run’s event was a push. Moving notify and pages onto their own push workflow would be what lets the extra Maven test go. `gufo-markup` `main` has branch protection off, so a direct push is allowed there. The release workflow still tests that push before a tag.

```mermaid
flowchart TD
  push["Push to main"]
  push --> gateRun["caller gate.yml"]
  push --> releaseRun["caller release.yml"]
  gateRun --> sharedGate["gufo-ci gate.yml"]
  sharedGate --> notify["gufo-ci notify.yml"]
  notify --> dependents["dep-updated to direct dependents in deps.yaml"]
  releaseRun --> sharedRelease["gufo-ci release.yml"]
  sharedRelease --> innerGate["gate.yml at the release pin"]
  innerGate --> cut["CalVer tag, ontology.zip, GitHub Release"]
  cut --> site["RDF on CommonDataFormats"]
  cut --> rodin["eventb.yml attach, when the caller has rodin-save"]
  gateRun --> pagesRun["caller pages.yml"]
  pagesRun --> diagram["gufo-ci pages.yml and gufo-viz"]
```

Opening a pull request, updating it, or pushing the pull request’s head branch runs the caller `gate.yml`. The `gate` job calls the shared gate. The `notify` job’s condition is a push, so on a pull request that job stays idle and nothing is dispatched. Release listens only for a push to `main`, so a pull request cuts no tag.

Pages is a second workflow. GitHub starts it whenever a gate run completes, including a pull-request gate. Its job then requires the finished gate’s event to be a push to the default branch, or a manual dispatch of pages itself. On a pull request the pages job is skipped, and the shared `pages.yml` is not called. A repository that has `eventb.yml` still proves on the pull request. Attach stays off until the release job on `main`. A red gate leaves that Rodin result visible.

## Gate

**Trigger.** The shared workflow is `workflow_call` only. Specification callers listen for every pull request, a push whose branch name is `main`, and a manual dispatch. The push filter is the literal name `main`. `gufo-spec-archetype`, and the caller it copies, lists both `main` and `master`, and its notify job then keeps the push whose name equals the default branch. A pull request into any base branch runs the gate. The release workflow calls this same file before it tags, at the release pin.

**What it does.** It checks out the caller, reads `ci/upstream.lock`, and fetches each pin. `gufo-coverage` and `gufo-harness` are installed with Maven. Every other pin is bridged to the sibling path the tests already use. It then runs that repository’s own `./mvnw test` on Java 25. When `ci/policy.properties` says `iso`, committed PDFs fail the job. When `ontology/coverage.ttl` is present, the job writes a clause-coverage summary. A repository with no lock file gates itself alone.

**What it calls.** The caller repository’s Maven wrapper, the pinned upstream repositories named in `ci/upstream.lock`, and `scripts/coverage-summary.mjs` from the same `gufo-ci` pin when a coverage file exists.

```mermaid
flowchart TD
  entry["workflow_call from the caller gate, or from release.yml"]
  entry --> lock{"ci/upstream.lock present"}
  lock -->|yes| fetch["Fetch each pin"]
  lock -->|no| mvn["mvnw test"]
  fetch --> maven["Install gufo-coverage, then gufo-harness"]
  fetch --> bridge["Bridge every other pin as a sibling"]
  maven --> mvn
  bridge --> mvn
  mvn --> pdf["PDF guard when the copyright policy is iso"]
  pdf --> summary["Coverage summary when ontology/coverage.ttl exists"]
```

## Notify

**Trigger.** A job inside the caller `gate.yml`. It runs after the gate job is green. On the specification callers the condition is a push to the ref `refs/heads/main`. On the archetype caller the condition is a push to whatever the repository’s default branch is named. Pull requests and manual dispatches skip it.

**What it does.** It reads `deps.yaml` from the `gufo-ci` pin and finds the direct dependents of the repository that just merged. Each dependent receives a `repository_dispatch` named `dep-updated`, carrying the upstream repository name and the merge SHA. A repository with an empty dependent list ends successfully. The graph is the inverse of each repository’s `ci/upstream.lock`, and it stays acyclic. One hop only: the next repository notifies its own dependents after its bump pull request merges.

`gufo-coverage`, `gufo-harness`, and `gufo-markup` list nearly every specification. `gufo-citation` lists a smaller set. Specification-to-specification edges are narrower, such as `gufo-sgml` to `gufo-xml1.0`, `gufo-dsssl`, `gufo-grove`, and `gufo-hytime`. `gufo-viz` is absent from `deps.yaml`.

**What it calls.** `deps.yaml` in `gufo-ci`, then the GitHub dispatch API on each direct dependent.

```mermaid
flowchart LR
  gate["Green gate on a push to main"] --> notify["notify.yml"]
  notify --> deps["deps.yaml at the notify pin"]
  deps --> one["dep-updated on dependent A"]
  deps --> two["dep-updated on dependent B"]
```

## Cascade

**Trigger.** The caller listens for `repository_dispatch` type `dep-updated`. The payload is the upstream name and the merged SHA. One cascade runs per upstream name; a newer dispatch for that same upstream cancels the older run.

**What it does.** It checks that `ci/upstream.lock` pins that upstream. It rewrites the pin to the new SHA, pushes a `dep-bump/<repo>-<short-sha>` branch, and opens a pull request onto `main`. An existing open pull request for that branch is left in place and updated by the push. A pin that already matches the SHA ends the job with no pull request. A name missing from the lock fails the job. The new pull request runs the dependent’s gate. A green gate can merge; a red gate leaves the pull request open. The merge is a push to `main`, so the dependent then notifies its own dependents.

**What it calls.** `scripts/bump-lock.mjs` from the cascade pin, then the GitHub pull-request API.

```mermaid
flowchart TD
  dispatch["dep-updated"] --> lock{"Name is in ci/upstream.lock"}
  lock -->|no| fail["Job fails"]
  lock -->|yes| bump["Rewrite the pin to the merge SHA"]
  bump --> same{"Pin already matches"}
  same -->|yes| done["Stop, no pull request"]
  same -->|no| pr["Pull request onto main"]
  pr --> gate["Dependent gate.yml"]
  gate --> merge["Merge onto main"]
  merge --> next["That repository's notify.yml"]
```

## Release

**Trigger.** The caller runs on a push to `main`. The shared workflow is `workflow_call` only. One release runs at a time for that repository. A later merge waits. The running release is not cancelled. Creating the CalVer tag does not start another release: the caller does not listen for tags.

**What it does.** Its first job is `gate.yml` from the same pin. A red gate stops the release, with no tag. On a green gate, a tree that contains `ontology/**/*.ttl` builds `ontology.zip` (Turtle, RDF/XML from Apache Jena riot 4.10.0, and an OASIS XML catalog), pushes one lightweight tag `vYYYY.MM.DD.N`, and publishes a GitHub Release of that zip. The date is the merge commit’s committer timestamp in UTC. `N` is the same-day counter. A tag that already points at that commit is reused. A tree with no Turtle ontology succeeds and publishes nothing, which is the `gufo-harness` case. The job then copies that release’s `https://hiltonroscoe.com/ns/` documents onto `HiltonRoscoe/CommonDataFormats`, the site for hiltonroscoe.com. The workflow output `release-tag` is that CalVer name, empty when nothing was published. `v1` on `gufo-ci` is the workflow pin. This release does not move it.

**What it calls.** `gate.yml` in `gufo-ci`, then `scripts/document-path.ps1`, `scripts/publish-ontology.ps1`, and `scripts/publish-documents.ps1` from that pin, then the GitHub Release for the caller repository and a push to `CommonDataFormats`.

```mermaid
flowchart TD
  push["Caller release.yml on push to main"] --> gate["gate.yml at the release pin"]
  gate -->|red| stop["No tag and no release"]
  gate -->|green| ttl{"ontology Turtle present"}
  ttl -->|no| empty["Success, empty release-tag"]
  ttl -->|yes| zip["ontology.zip"]
  zip --> tag["Lightweight tag vYYYY.MM.DD.N"]
  tag --> gh["GitHub Release"]
  tag --> cdf["CommonDataFormats"]
  gh --> out["Output release-tag"]
```

## Event-B

**Trigger.** Shared `eventb.yml` is `workflow_call` only. A repository opts in with its own `eventb.yml`, which runs on a pull request, a push to `main`, and a manual dispatch. That caller leaves `attach` off. A repository that also wants the proved save on the GitHub Release adds a `rodin-save` job to its release caller. That job needs the release job, sets `attach` true, and passes `release-tag` from the release output. `gufo-serialization31` has that shape. A repository with no Event-B caller never runs Rodin.

**What it does.** It checks out the caller and runs the Rodin headless prover on Java 25. The proved zips are the artifact `rodin-save`. When `attach` is true, those zips are also uploaded to the CalVer release named by `release-tag`. The tag has to match `vYYYY.MM.DD.N`. This check is `eventb / rodin`. It is independent of `gate / gate`.

**What it calls.** `scripts/eventb-prove.ps1` from the eventb pin, the Rodin headless image, the artifact upload, and, when attaching, the GitHub Release named by the tag.

```mermaid
flowchart TD
  pr["caller eventb.yml on pull request or push"] --> prove["eventb.yml prove"]
  rel["caller release.yml job rodin-save"] --> prove
  prove --> zip["Artifact rodin-save"]
  prove --> attach{"attach is true"}
  attach -->|yes| upload["Upload the zips to release-tag"]
  attach -->|no| keep["Artifact only"]
```

## Pages

**Trigger.** The caller listens for the workflow named `gate` to complete, and for a manual dispatch. The shared job runs when the dispatch is manual, or when that gate run succeeded, the gate’s event was a push, and the branch was the default branch. A red gate, a pull-request gate, and a gate on any other branch do not render. The pages run does not fail `gate / gate`.

**What it does.** It checks out the ontology commit the gate just built. With no `ci/viz.json`, the job stays green and draws nothing. With that file, it builds the pinned `gufo-viz` commit (`viz-ref` on the workflow; the default is commit `e513386381aa7a6e761cb768ddf425cdbeee83b7`, and a caller can pass another SHA) and renders one `index.html` from the T-box modules listed in the config. A render that writes no HTML stays green. When the repository already has a GitHub Pages site, the job deploys that HTML. When it has no site, the HTML stays on the run as the artifact `gufo-viz-site` and the job stays green. This workflow does not create a Pages site. `gufo-viz` is outside `deps.yaml` and outside `ci/upstream.lock`. No caller passes `viz-ref`, so each pages run uses the default baked into the pinned `pages.yml`.

A push to `gufo-viz` runs that repository’s own test workflow. It leaves every ontology pages run where it is. `gufo-viz` has no notify job and no `dep-updated` dispatch. The default `viz-ref` is a commit SHA, which today is also `gufo-viz` `main` (3 December 2026, 8:20 AM ET). The next commit on `gufo-viz` stays unused until `viz-ref` changes in `pages.yml`, the ontology caller pins that new `pages.yml` commit, and pages starts again: a later green gate on a push to the default branch, or a manual dispatch. A new pin by itself waits for one of those two.

This is the diagram site on the ontology repository. The RDF on hiltonroscoe.com is the release workflow’s copy to `CommonDataFormats`.

**What it calls.** `HiltonRoscoe/gufo-viz` at `viz-ref`, the Pages API on the caller repository, and `actions/deploy-pages` when a site already answers.

```mermaid
flowchart TD
  gate["caller gate succeeded on a default-branch push"] --> pages["pages.yml"]
  manual["Manual dispatch"] --> pages
  pages --> vizjson{"ci/viz.json present"}
  vizjson -->|no| skip["Green, nothing drawn"]
  vizjson -->|yes| render["Build gufo-viz and render index.html"]
  render --> html{"index.html written"}
  html -->|no| skip2["Green, nothing deployed"]
  html -->|yes| site{"Pages site already exists"}
  site -->|yes| deploy["Deploy index.html"]
  site -->|no| artifact["Keep the gufo-viz-site artifact"]
```
