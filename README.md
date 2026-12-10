# Restore Hub Ruby SDK

[![CI](https://github.com/restorehub-dev/restorehub-ruby/actions/workflows/ci.yml/badge.svg)](https://github.com/restorehub-dev/restorehub-ruby/actions/workflows/ci.yml)
[![Gem Version](https://badge.fury.io/rb/restorehub.svg)](https://rubygems.org/gems/restorehub)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/restorehub-dev/restorehub-ruby/blob/main/LICENSE)

Official Ruby client for the [Restore Hub](https://restorehub.net) API: Discord verification,
member restore and server backups. Ruby 3.1+, `net/http` only, no runtime dependencies.

## Install

```ruby
gem "restorehub", "~> 1.0"
```

## Quickstart

```ruby
require "restorehub"

client = Restorehub::Client.new(api_key: ENV["RESTOREHUB_API_KEY"]) # rh_...

client.servers.list
server = client.servers.get("srv_123")
client.backups.create("srv_123", { name: "nightly" })
client.server_config.update_widget("srv_123", { isEnabled: true, allowedOrigins: ["https://example.com"],
                                                buttonText: "Verify", buttonColor: "#5865F2",
                                                buttonTextColor: "#fff" }, query: { dryRun: 1 })
job = client.members.mass_dm("srv_123", { message: "Hello!" })
client.members.get_job(job.dig("data", "jobId"))
```

Every one of the 182 operations in the [OpenAPI spec](openapi/openapi.json) is a method, grouped by
tag: `account`, `ads`, `alerts`, `analytics`, `api_keys`, `audit_log`, `backups`, `billing`,
`blacklist`, `bots`, `discord_glue`, `domains`, `firewall`, `marketplace`, `members`,
`oauth_clients`, `oauth_provider`, `panels`, `public`, `server_config`, `servers`, `teams`,
`templates`, `upload`, `whitelist`, `widget`. Signatures are
`method(*path_params, body_or_query = nil, query: nil, request_options: nil)`; each method's
comment in [`lib/restorehub/generated.rb`](lib/restorehub/generated.rb) names its HTTP route.
Pass bodies as a Hash in braces. Responses are parsed JSON Hashes.

Uploads: pass an IO and the body is sent as multipart, e.g.
`client.upload.create({ file: File.open("logo.png") })`.

## Pagination

```ruby
client.paginate(client.members, :list_pulls, "srv_123", source: "widget", limit: 200).each do |pull|
  puts pull["status"]
end
```

`paginate` follows `nextCursor` until it is absent, and also walks page-numbered lists. It fetches
pages one at a time, as the rate limiter expects.

## Errors

Non-2xx responses raise a subclass of `Restorehub::APIError` with `status`, `code`, `details`,
`required_scope` and the raw `body`:

| Status | Class |
|---|---|
| 400 | `BadRequestError` (see `details["issues"]`) |
| 401 | `AuthenticationError` |
| 403 | `PermissionDeniedError`, or `PlanLimitError` for plan/limit gates |
| 404 | `NotFoundError` |
| 409 | `ConflictError` |
| 429 | `RateLimitError` |
| 5xx | `ServerError` |

Plan and limit errors expose `plan`, `plan_source`, `required_plan`, `limit`, `upgrade_url` and
`retry_after`; `plan_error?` is true for them. Surface `upgrade_url` to the user; don't retry.
Network failures raise `Restorehub::ConnectionError`.

## Retries

429s are retried for every method, honoring `Retry-After` (or `retryAfter`) when it is at most
`max_retry_wait` seconds (default 60). 5xx and connection errors are retried with exponential
backoff for GET/PUT/DELETE only, because most writes are not idempotent; set
`retry_non_idempotent: true` to change that. `max_retries` defaults to 3.

```ruby
Restorehub::Client.new(api_key: "rh_...", max_retries: 5, timeout: 30, retry_non_idempotent: false)
```

## Webhooks

Get a signing secret from `client.server_config.rotate_widget_webhook_secret(server_id)`, then verify
each delivery on the **raw** body:

```ruby
event = Restorehub::Webhook.construct_event(raw_body, headers["X-RestoreHub-Signature"], secret)
# or Restorehub::Webhook.verify(raw_body, header, secret) # => true/false
```

The check uses a constant-time compare and rejects timestamps more than 300 seconds off
(`tolerance:` to change). Deliveries can repeat, so de-duplicate on `event["id"]`. See
[`examples/rack_webhook.ru`](examples/rack_webhook.ru) and
[`examples/rails_webhooks_controller.rb`](examples/rails_webhooks_controller.rb).

## OAuth provider

`client.oauth_provider` covers the discovery, JWKS and userinfo endpoints. For the authorize,
token and revoke steps (PKCE, client auth, refresh), use a standard OAuth 2.0 / OIDC library such
as [`oauth2`](https://rubygems.org/gems/oauth2) or
[`openid_connect`](https://rubygems.org/gems/openid_connect) pointed at the issuer
`https://api.restorehub.net/api/oauth2`.

## Development

```sh
bundle install
script/generate          # regenerate lib/restorehub/generated.rb from openapi/openapi.json
bundle exec rake         # rspec + rubocop
```

## License

MIT. See [LICENSE](LICENSE).
