# Design for The Observability Universe

## Data contract

Capture a clean synthetic dataset via the real PostgreSQL-backed read API. Join all pages of /api/v1/traces and /api/v1/traces/{traceId} to a known receipt-time ledger. Include a cross-service parent, overlapping children, an error, zero duration and an orphan. Use decimal strings for exact nanoseconds. Optional teaching metadata identifies program, paragraph, database and scheduled batch by traceId plus spanId. No live API connection on Pages.

Use a release-local manifest containing schema version 1, project, producer commit, synthetic flag true and an explicit list of assets with relative paths, byte lengths and SHA-256 digests. Validate size, schema, references and digest before use. Cap decoded fixtures at 4 MiB in total. Reject absolute paths, parent traversal, unknown versions, broken links and missing provenance. Build from a clean allowlist. Reject secrets and real operational data before packaging.

## Rendering and computation

UNIVERSE consumes up to 128 spans per trace and at most 32 traces. Index by traceId and spanId. Compute exact offsets before scaling to bounded scene coordinates at build time in COBOL. Keep dates and exact durations as decimal strings for display. The waterfall uses a common time axis and one row per span. The text fallback retains the waterfall, dependencies, replay cursor and all filters.

Use cob3d createEngine, createCast, cast.passes and engine.build. Use cobgl compile with the JS target for reviewed fixed-format COBOL state calculations and its GLSL target for material passes. Keep JavaScript to loading, tables, accessibility and browser I/O. Never compile fixture text. For each frame poll input, step controls, begin, pin and pick using current camera matrices, then end. Overlay gets pointer priority and draws last. Cross-check the same calculation against GnuCOBOL. Keep the DOM inspector usable during GPU initialization or failure.

## Ownership and approvals

In the implementation PR add project.yaml component pages (path site, kind tool, depends_on []), add pages to tests dependencies and no_go_to scope, register pages (kind api, stability experimental, spec specs/implemented/interactive-pages/SPEC.md), commands site and site_check for make site and make site-check, and generated build/pages via make site. Include site-check in validation without removing gates. No public CALL interface or copybook change. Exchange data with the product via generated fixtures only.

Proposed pins are [cob3d](https://github.com/cobolverse/cob3d/tree/237ed24f730d138306706d296f3b02511d76ecf5) and its bundled [cobgl](https://github.com/cobolverse/cobgl/tree/58c42262ca1d0ed3b140f5be214b16723cccbc90). No redistribution license was located in the inspected engine trees. On 2026-12-31 owner @iladin, acting as rights holder, authorized MIT redistribution of the pinned cob3d and bundled cobgl sources; the vendored copies remain unmodified with their upstream MIT license and notice intact, and the approval is recorded in each site engine NOTICE.txt. Record upstream revisions, licenses, notices and hashes with unmodified copies. Review and pin browser tooling and Actions before use. Require human dependency approval and protected-path authorization for project.yaml and the Pages workflow. Deploy the checked artifact only from approved main. No PR deployment privileges.

## Alternatives and risks

A recording alone cannot support selection, independent timing or accessibility. A second graphics engine would duplicate camera and picking behavior. Compare the GPU with reference output, keep timing data independent of frame rate and expose a nonvisual representation for every selectable object.
