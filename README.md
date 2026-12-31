# cobserve

PostgreSQL-backed observability platform for COBOL applications.

**Design review** · No product release yet. The executable and test scores in this branch belong to the inherited Luhn example. Do not deploy it as cobserve.

[![CI](https://github.com/cobolverse/cobserve/actions/workflows/ci.yml/badge.svg)](https://github.com/cobolverse/cobserve/actions/workflows/ci.yml)
[![Security](https://github.com/cobolverse/cobserve/actions/workflows/security.yml/badge.svg)](https://github.com/cobolverse/cobserve/actions/workflows/security.yml)

## First milestone

Inspect a stored trace through a live waterfall backed by transactional PostgreSQL storage.

[Proposed contract](specs/proposed/trace-store/SPEC.md) · [Components and interfaces](specs/proposed/trace-store/DESIGN.md) · [Acceptance cases](specs/proposed/trace-store/TEST-CASES.md)

The owner reviews the scope, dependencies and interface retirement before implementation. See [the approval process](specs/README.md). Source, architecture manifest and tests change together in a later PR.

## Check this branch

Use the devcontainer or GnuCOBOL 3.2, Python 3.10+ with PyYAML and jsonschema, ShellCheck, Bash, Git and Make. These commands verify the repository and its inherited sample.

```sh
make setup
make check-specs
make validate
FULL=1 make validate
```

## Related work

[cobinstrument](https://github.com/cobolverse/cobinstrument) generates calls to [cobotel](https://github.com/cobolverse/cobotel). The SDK can target an existing backend or [cobcollect](https://github.com/cobolverse/cobcollect). The collector can write files or forward to [cobserve](https://github.com/cobolverse/cobserve). These links describe the proposed integration.

[Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT license](LICENSE)

[Interactive Pages proposal](specs/proposed/interactive-pages/SPEC.md) · [Integration evidence and roadmap](docs/FIRST-TRACE.md)
