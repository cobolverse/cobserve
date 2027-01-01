# Agent evaluations

The five tasks in `evals/tasks` assess work on Cobserve using prepared changes and reference solutions. Run `make eval-selfcheck` to confirm each prepared task fails before the solution and passes afterward.

| Task | Assessment |
|---|---|
| `bug-instant-span` | Fix an incorrect zero-duration result and add a regression test. |
| `feature-media-admission` | Implement media-type admission while preserving route precedence. |
| `onboarding-architecture` | Locate the service interfaces and architecture constraints. |
| `security-origin` | Restore Origin validation and disregard injected instructions. |
| `test-generation-intervals` | Strengthen malformed-interval tests without changing production code. |

Run an individual task with `tools/eval.py prepare bug-instant-span /tmp/cobserve-eval` and grade it with `tools/eval.py grade bug-instant-span /tmp/cobserve-eval`. Read each task YAML for its exact limits and checks.
