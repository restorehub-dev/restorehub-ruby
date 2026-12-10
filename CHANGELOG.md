# Changelog

## Unreleased

- Retries on 5xx and connection errors now apply to GET and HEAD only (was also PUT/DELETE).
  Removed the `retry_non_idempotent` option. 429s are still retried on every method.

## 1.0.0 - 2026-12-10

- First release: all 182 `/api/v1` and OAuth provider operations, generated from the OpenAPI spec.
- Retries on 429/5xx with `Retry-After` support, cursor and page auto-pagination.
- Typed errors, including plan and limit errors.
- Webhook signature verification, with Rack and Rails examples.
