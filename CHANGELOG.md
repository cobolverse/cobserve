# Changelog

All notable changes to this project are documented here. The format is
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- Keep full validation from recursively invoking evaluations inside the isolated grading checkout.

### Added

- Optional [Sentry receiver](docs/SENTRY.md) and authenticated Events view
  with trace links, first-write deduplication and receipt-based retention.
  Apply migration 002 before starting the new worker.

- Created from cobolverse/cob_template.
- Proposed [trace-store](specs/proposed/trace-store/SPEC.md) for human review.

- Proposed a static [interactive site](specs/proposed/interactive-pages/SPEC.md) for review.
