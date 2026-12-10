# frozen_string_literal: true

# config/routes.rb:  post "/webhooks/restorehub", to: "restorehub_webhooks#create"
class RestorehubWebhooksController < ActionController::API
  def create
    event = Restorehub::Webhook.construct_event(
      request.raw_post,
      request.headers["X-RestoreHub-Signature"],
      Rails.application.credentials.restorehub_webhook_secret
    )
    # De-duplicate on event["id"]; deliveries are retried and may repeat.
    RestorehubEventJob.perform_later(event) unless ProcessedWebhook.exists?(event_id: event["id"])
    head :no_content
  rescue Restorehub::SignatureVerificationError, JSON::ParserError
    head :bad_request
  end
end
