---
name: platform-operations-runbook
version: 3.4
owner: platform-team
updated: 2026-01-15
---
# Platform Operations Runbook

This runbook documents standard procedures for building, verifying, deploying, and troubleshooting microservices in a multi-environment cluster.

## Architecture Overview

Every service exposes a health endpoint on `/healthz` and a readiness endpoint on `/readyz`. Traffic enters through the edge proxy, passes rate limiting, and routes by path prefix to stateless workers.

| Service | Language | Port | SLA | Owner |
| --- | --- | --- | --- | --- |
| api-gateway | Go | 8080 | 99.95% | core-infra |
| auth-worker | Rust | 8081 | 99.99% | security |
| billing-sync | TypeScript | 8082 | 99.90% | commerce |
| search-indexer | MoonBit | 8083 | 99.90% | discovery |
| report-batch | Python | 8084 | 99.50% | analytics |

## Local Development Setup

Install the pinned toolchain versions before running any local checks.

```sh
# These comments inside fenced code blocks must not be treated as headings
make bootstrap
make check
make test
```

Verify that local containers bind only to `127.0.0.1` and never expose admin ports publicly.

### Environment Variables

- `APP_ENV`: one of `dev`, `staging`, `prod`
- `LOG_LEVEL`: `debug`, `info`, `warn`, `error`
- `MAX_CONCURRENCY`: default `16`, capped at `64` in production
- `CACHE_TTL_SECONDS`: default `300`

### Coding Conventions

- Keep pure logic isolated from I/O adapters so unit tests execute in under 500ms.
- Prefer structured logs in JSONL format with explicit `trace_id` and `service` fields.
- Never log credentials, bearer tokens, or raw customer payloads.
- Always run linters and snapshot tests before opening a pull request.

## Release Checklist

Before promoting a release candidate from staging to production, verify every item:

- [x] Unit tests and integration tests green on CI
- [x] Database migrations verified as backward-compatible
- [ ] Canary latency p99 stays under 120ms for 15 minutes
- [ ] Error budget burn rate stays below 1.0x
- [ ] Rollback artifact hash recorded in release notes

Reference links:
- [Deployment Pipeline](https://example.org/docs/pipeline)
- [Incident Response Guide](https://example.org/docs/incidents)
- [Observability Dashboard](https://example.org/dashboards/overview)

## Deployment Procedure

### Canary Rollout

1. Tag the commit with semantic version `vX.Y.Z`.
2. Deploy 5% traffic to canary pods and monitor error rate, saturation, and tail latency.
3. Promote to 25%, 50%, and finally 100% if metrics remain within thresholds.

### Emergency Rollback

If error rate exceeds 1% or p99 latency doubles for 3 consecutive minutes:

```sh
# Immediate rollback command
deployctl rollback --env prod --reason "canary-regression"
deployctl status --env prod
```

Notify the on-call channel immediately and capture the failing commit SHA and sample trace IDs before clearing pods.

## Troubleshooting Playbook

### High Memory Usage

Inspect heap profiles and check whether unbounded in-memory caches or unclosed streams accumulated under burst traffic. Verify `CACHE_TTL_SECONDS` and container memory limits.

### Downstream Timeout Spikes

Check circuit-breaker state and retry budgets. Avoid retry storms by ensuring exponential backoff with jitter is enabled on all HTTP clients.

### Queue Backlog Growth

Scale worker replicas horizontally if dead-letter counts remain flat. If dead-letter counts rise sharply, inspect schema validation errors before scaling consumers.

## Appendix: Escalation Matrix

| Severity | First Response | Escalation Window | Channel |
| --- | --- | --- | --- |
| SEV-1 | 5 min | 15 min | #inc-critical |
| SEV-2 | 15 min | 60 min | #inc-major |
| SEV-3 | 4 hours | Next business day | #ops-triage |
