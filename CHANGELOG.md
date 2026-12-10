# Changelog

## 1.0.0 - 2026-12-10

- First release: all 182 `/api/v1` and OAuth provider operations, generated from the OpenAPI spec.
- Retries on 429/5xx with `Retry-After` support, cursor and page auto-pagination.
- Typed errors, including plan and limit errors.
- Webhook signature verification, with Rack and Rails examples.
