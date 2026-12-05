# gUFO family catalog

Index of the `gufo-*` family. Manually curated; mirrors [deps.yaml](deps.yaml) and each repository's `ci/policy.properties` and `ci/upstream.lock`.

| Repository | Role | Upstreams | Copyright policy | Branch | Latest tag |
|---|---|---|---|---|---|
| gufo-coverage | Coverage vocabulary (Maven jar) | — | none | main | v0.1.0 (bootstrap) |
| gufo-harness | Shared gate library (core, pdf, html) | gufo-coverage | none | main | v0.1.0 (bootstrap) |
| gufo-markup | Shared middle ontology — root of the spec graph | gufo-coverage, gufo-harness | original | main | v0.1.0 (bootstrap) |
| gufo-sgml | ISO 8879 SGML ontology | gufo-coverage, gufo-harness, gufo-markup | iso | main | v0.1.0 (bootstrap) |
| gufo-dsssl | ISO/IEC 10179 DSSSL ontology | gufo-coverage, gufo-harness, gufo-markup, gufo-sgml | iso | main | v0.1.0 (bootstrap) |
| gufo-hytime | ISO/IEC 10744 HyTime ontology | gufo-coverage, gufo-harness, gufo-markup, gufo-sgml | iso | main | v0.1.0 (bootstrap) |
| gufo-grove | Grove model ontology | gufo-coverage, gufo-harness, gufo-markup, gufo-sgml | iso | main | v0.1.0 (bootstrap) |
| gufo-xml1.0 | W3C XML 1.0 ontology | gufo-coverage, gufo-harness, gufo-markup, gufo-sgml | w3c | main | v0.1.0 (bootstrap) |
| gufo-xmlns | W3C XML Namespaces ontology | gufo-coverage, gufo-harness, gufo-markup, gufo-xml1.0 | w3c | main | v0.1.0 (bootstrap) |
| gufo-xpath1.0 | W3C XPath 1.0 ontology | gufo-coverage, gufo-harness, gufo-markup, gufo-xml1.0 | w3c | main | v0.1.0 (bootstrap) |
| gufo-spec-archetype | Maven archetype for new spec repositories | gufo-coverage, gufo-harness, gufo-markup | none | main | v0.1.0 (bootstrap) |
| gufo-viz | Turtle → OntoUML visualization (Node). `pages.yml` pins a commit and renders `ci/viz.json`; not a Maven upstream | — | — | main | — |

Dependency edges (verified in code, confirmed by the owner): sgml → markup; dsssl, hytime, grove, xml1.0 → markup, sgml; xmlns, xpath1.0 → markup, xml1.0; every spec → coverage, harness (Maven); archetype → coverage, harness, markup (self-test generates a spec that gates against markup).

Status of each phase of each specification lives in the repository's own coverage registry (`ontology/coverage.ttl`), summarized in every gate run.
