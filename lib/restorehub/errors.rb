# frozen_string_literal: true

module Restorehub
  # Base class for every error raised by this gem.
  class Error < StandardError; end

  # Raised when a request never got an HTTP response (DNS, TLS, timeout, reset).
  class ConnectionError < Error; end

  # Raised for any non-2xx response. Fields come from the error envelope
  # `{ "error", "code", "details", "requiredScope", ... }` and, for plan and
  # limit gates, the PlanError body (`plan`, `limit`, `upgradeUrl`, ...).
  class APIError < Error
    attr_reader :status, :body, :headers, :code, :details

    def initialize(status:, body:, headers: {})
      @status = status
      @body = body.is_a?(Hash) ? body : {}
      @headers = headers
      @code = @body["code"]
      @details = @body["details"]
      message = @body["error"] || (body.is_a?(String) && !body.empty? ? body : "HTTP #{status}")
      super("#{message} (HTTP #{status}#{", #{@code}" if @code})")
    end

    def required_scope = @body["requiredScope"] || @details&.dig("requiredScope")
    def your_scopes = @body["yourScopes"]
    def plan = @body["plan"]
    def plan_source = @body["planSource"]
    def required_plan = @body["requiredPlan"]
    def limit = @body["limit"]
    def upgrade_url = @body["upgradeUrl"]

    # Seconds to wait, from the body's retryAfter or the Retry-After header.
    def retry_after
      value = @body["retryAfter"] || @headers["retry-after"]
      value && Float(value, exception: false)
    end

    def plan_error? = !upgrade_url.nil?

    def self.from_response(status, body, headers = {})
      klass = if status.between?(500, 599) then ServerError
              elsif status == 429 then RateLimitError
              elsif status == 403 && body.is_a?(Hash) && body["upgradeUrl"] then PlanLimitError
              else
                { 400 => BadRequestError, 401 => AuthenticationError, 403 => PermissionDeniedError,
                  404 => NotFoundError, 409 => ConflictError }.fetch(status, APIError)
              end
      klass.new(status: status, body: body, headers: headers)
    end
  end

  # 400: validation, see details["issues"]
  # 400: validation, see details["issues"]
  class BadRequestError < APIError; end
  # 401: missing or invalid key
  class AuthenticationError < APIError; end
  # 403: missing scope, see required_scope
  class PermissionDeniedError < APIError; end
  # 403 with upgradeUrl: plan or limit gate
  class PlanLimitError < PermissionDeniedError; end
  # 404
  class NotFoundError < APIError; end
  # 409
  class ConflictError < APIError; end
  # 429: rate limit or cooldown (plan fields may be set)
  class RateLimitError < APIError; end
  # 5xx
  class ServerError < APIError; end

  # Raised by Webhook.verify! / construct_event when a signature is bad or stale.
  class SignatureVerificationError < Error; end
end
