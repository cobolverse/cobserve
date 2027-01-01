# The one interface for humans, agents and CI. `make help` lists it.
# Every target an agent needs is also in project.yaml (commands), and CI
# runs these same targets, so "passes locally" and "passes in CI" agree.

COBC     ?= cobc
COBFLAGS ?= -Wall -Werror
PYTHON   ?= python3
# GnuCOBOL's default C flags repeat -D_FORTIFY_SOURCE and gcc warns about it.
export COB_CFLAGS ?= -pipe -std=gnu17

BIN      := build/cobserve
APP_SRC  := src/app/COBSERVE.cbl
LIB_SRC  := $(wildcard src/lib/*.cbl)
COPYBOOK := $(wildcard src/copy/*.cpy)

.DEFAULT_GOAL := help
.PHONY: help setup build test test-fast unit property golden lint format \
        format-check check-architecture check-project check-specs \
        check-standard check-workflows check-tools docs mutation coverage \
        validate eval-list eval-selfcheck report clean update-cutlass \
        sync-agents

help: ## list the targets
	@grep -hE '^[a-z-]+( [a-z-]+)*:.*## ' $(MAKEFILE_LIST) | \
	  awk -F':.*## ' '{printf "  make %-22s %s\n", $$1, $$2}'

setup: ## check the toolchain, install what's missing (idempotent)
	@scripts/setup.sh

build: $(BIN) ## compile build/cobserve

$(BIN): $(APP_SRC) $(LIB_SRC) $(COPYBOOK) build/transport.o build/envelope.o src/app/CVROUTE.cbl
	$(COBC) -x $(COBFLAGS) -I src/copy -o $@ $(APP_SRC) src/app/CVROUTE.cbl $(LIB_SRC) build/transport.o build/envelope.o -lmicrohttpd -lpq -lcrypto

build/%.o: src/transport/%.c src/transport/envelope.h
	@mkdir -p build
	$(CC) -std=gnu17 -Wall -Wextra -Werror -O2 -c $< -o $@

build/cvtime: tests/property/CVCHECK.cbl $(LIB_SRC) $(COPYBOOK)
	@mkdir -p build
	$(COBC) -x $(COBFLAGS) --debug -I src/copy -o $@ $< $(LIB_SRC)

test: ## every test suite: unit, property, golden
	@scripts/test.sh

test-fast: ## the same suites with fewer property cases (mutation runs this)
	@PROP_CASES=$${PROP_CASES:-1000} scripts/test.sh

unit property golden: ## one suite
	@scripts/test.sh $@

lint: ## COBOL lint (layout, style, cobc -Werror) and the repo checks
	@scripts/lint.sh

format: ## rewrite sources into the house format
	@$(PYTHON) tools/cobol_fmt.py

format-check: ## fail if make format would change anything
	@$(PYTHON) tools/cobol_fmt.py --check

check-project: ## project.yaml matches its schema and the tree
	@$(PYTHON) tools/project.py

check-architecture: ## the COPY/CALL graph obeys project.yaml
	@mkdir -p build
	@$(PYTHON) tools/check_architecture.py --json build/architecture.json

check-specs: ## every spec test case has a test
	@$(PYTHON) tools/check_specs.py

check-standard: ## the repo meets STANDARD.md (standard.yaml)
	@$(PYTHON) tools/check_standard.py

check-workflows: ## actions pinned to SHAs, least-privilege permissions
	@$(PYTHON) tools/check_workflows.py

check-tools: ## the checks' own tests
	@$(PYTHON) -m unittest discover -s tools/tests -t . -q

docs: ## regenerate generated docs (docs/architecture.mmd)
	@$(PYTHON) tools/check_architecture.py --write-docs

sync-agents: ## regenerate .claude/skills and .claude/agents from their sources
	@$(PYTHON) tools/sync_agents.py

mutation: ## mutation testing of src/lib; fails under quality.mutation.min_score
	@$(PYTHON) tools/mutate.py

coverage: ## line coverage with cobcov (needs Rust and cobol2rust; CI has them)
	@scripts/coverage.sh

validate: ## every required check, in CI's order; run before every PR
	@scripts/validate.sh

eval-list: ## the agent evaluation tasks
	@$(PYTHON) tools/eval.py list

eval-selfcheck: ## each eval fails before its fix and passes after it
	@$(PYTHON) tools/eval.py selfcheck

report: ## write an agent run report: make report AGENT=... MODEL=... TASK=...
	@$(PYTHON) tools/agent_report.py write

update-cutlass: ## re-vendor cutlass at its newest commit
	@scripts/update-cutlass.sh

clean: ## remove build output
	rm -rf build

build/cvproject: tests/property/CVPROJECT.cbl $(LIB_SRC) $(COPYBOOK)
	@mkdir -p build
	$(COBC) -x $(COBFLAGS) --debug -I src/copy -o $@ $< $(LIB_SRC)

build/envelope.so: src/transport/envelope.c src/transport/envelope.h
	@mkdir -p build
	$(CC) -std=gnu17 -Wall -Wextra -Werror -O2 -fPIC -shared $< -o $@

.PHONY: sentry-test sentry-interop
sentry-test: build ## disposable PostgreSQL and loopback Sentry integration
	PATH="$$(pg_config --bindir):$$PATH" $(PYTHON) tests/integration/sentry.py

sentry-interop: build ## also exercise cobsentry, sentry-sdk and Chromium
	PATH="$$(pg_config --bindir):$$PATH" $(PYTHON) tests/integration/sentry.py --interop

.PHONY: replay site-test integration
replay: ## compare 5000 GnuCOBOL replay states with cobgl (Node 24)
	@mkdir -p build
	$(COBC) -x $(COBFLAGS) -o build/checkreplay tests/browser/CHECKREPLAY.cbl site/state/REPLAY.cob
	node tests/browser/replay.mjs
site-test: replay ## desktop, mobile and software fallback
	node tests/browser/site.cjs
integration: build ## dedicated, migrated PostgreSQL only
	python3 tests/integration/store.py

.PHONY: test-postgres-migrations
test-postgres-migrations: ## isolated database migration and authorization tests
	$(PYTHON) tests/integration/migrations.py
