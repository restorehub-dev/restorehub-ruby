# frozen_string_literal: true

# rackup examples/rack_webhook.ru   (RESTOREHUB_WEBHOOK_SECRET from the rotate endpoint)
require "json"
require "restorehub"

# Rack middleware: verifies X-RestoreHub-Signature on the raw body and stores the
# parsed event in env["restorehub.event"]. Rejects with 400 otherwise.
class RestorehubWebhookVerifier
  def initialize(app, secret:, path: "/webhooks/restorehub")
    @app = app
    @secret = secret
    @path = path
  end

  def call(env)
    return @app.call(env) unless env["PATH_INFO"] == @path && env["REQUEST_METHOD"] == "POST"

    raw = env["rack.input"].read
    env["rack.input"].rewind
    env["restorehub.event"] =
      Restorehub::Webhook.construct_event(raw, env["HTTP_X_RESTOREHUB_SIGNATURE"], @secret)
    @app.call(env)
  rescue Restorehub::SignatureVerificationError, JSON::ParserError
    [400, { "content-type" => "text/plain" }, ["invalid signature"]]
  end
end

use RestorehubWebhookVerifier, secret: ENV.fetch("RESTOREHUB_WEBHOOK_SECRET")

run lambda { |env|
  event = env["restorehub.event"]
  # Deliveries can repeat or arrive out of order: de-duplicate on event["id"].
  warn "received #{event['type']} #{event['id']}" if event
  [204, {}, []]
}
