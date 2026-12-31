---
id: interactive-pages
title: The Observability Universe
status: approved
owner: "@iladin"
approved_by: "@iladin"
interfaces: [pages]
---

# The Observability Universe

## Purpose

A deep indigo navigation chart links service stars, program planets and paragraph satellites to a conventional trace dashboard. Use bounded paths with a legend, distinct error symbols and timing labels.

## Behaviour

1. Start in dashboard mode. Search by trace ID or case-insensitive service or span name. Choose a receipt-time interval with inclusive start and exclusive end and an errors-only toggle. Recompute visible counts, error counts and duration bars. Select a trace to open its full captured waterfall. Preserve the filters when switching to Universe mode.
2. Pick a node or choose its accessible list row. Show its service, program, incoming and outgoing observed calls and exact timing information. Offer orbit and fly controls, keyboard movement, focus and home. Escape exits fly and restores focus. Replay, pause, step to next event or scrub a trace. Mark status 2 using a broken ring and an error label. Slow vessels along longer calls to match their duration. Zero durations are instant markers.
3. A separately labeled synthetic enrichment layer supplies paragraph satellites, scheduled batch fleets and database targets. Each joins a real fixture span by composite ID. Hide that layer when unavailable. Never infer an observed edge solely from a static name or draw an absent parent as a measured call.

Support Pause, Step and Reset without requiring a pointing device. Start paused on reduced-motion preference, disable drift, camera easing, pulses and continuous playback there, and update each step instantly. Keep the same data and controls on loss of WebGL 2. Missing or invalid fixture data clears the scene and offers a specific error, Retry and the documentation. Keep all fixture text inert.

## Public site contract

Serve relative static assets under `/cobserve/`. Provide linkable #demo, #install, #api, #architecture, #examples and #benchmarks sections. Include actual tested commands from the matching release, documented limits, a reproducible example, the repository and sibling project links. For every measured result show environment, revision, workload and method. Otherwise state that no result exists. Show synthetic data provenance adjacent to the demo.

## Compatibility and scope

This adds an experimental static interface after trace-store. No stable product API changes. No live backend, credentials, production telemetry, user uploads, third-party analytics or external runtime dependencies.
