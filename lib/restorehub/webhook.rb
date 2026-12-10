# frozen_string_literal: true

require "json"
require "openssl"

module Restorehub
  # Verifies `X-RestoreHub-Signature: t=<unix>,v1=<hex>` where
  # v1 = HMAC-SHA256(secret, "#{t}.#{raw_body}"). Always pass the raw body.
  module Webhook
    SIGNATURE_HEADER = "X-RestoreHub-Signature"
    DEFAULT_TOLERANCE = 300

    module_function

    def verify(raw_body, signature_header, secret, tolerance: DEFAULT_TOLERANCE, now: Time.now.to_i)
      verify!(raw_body, signature_header, secret, tolerance: tolerance, now: now)
    rescue SignatureVerificationError
      false
    end

    def verify!(raw_body, signature_header, secret, tolerance: DEFAULT_TOLERANCE, now: Time.now.to_i)
      raise SignatureVerificationError, "missing secret" if secret.nil? || secret.empty?

      pairs = signature_header.to_s.split(",").map { |p| p.strip.split("=", 2) }
      timestamp = Integer(pairs.find { |k, _| k == "t" }&.last.to_s, exception: false)
      candidates = pairs.filter_map { |k, v| v if k == "v1" }
      raise SignatureVerificationError, "malformed signature header" if timestamp.nil? || candidates.empty?
      raise SignatureVerificationError, "timestamp outside tolerance" if tolerance && (now - timestamp).abs > tolerance

      expected = sign(raw_body, secret, timestamp)
      raise SignatureVerificationError, "signature mismatch" unless candidates.any? { |c| secure_compare(expected, c) }

      true
    end

    # Verifies, then returns the parsed event Hash.
    def construct_event(raw_body, signature_header, secret, tolerance: DEFAULT_TOLERANCE)
      verify!(raw_body, signature_header, secret, tolerance: tolerance)
      JSON.parse(raw_body)
    end

    def sign(raw_body, secret, timestamp)
      OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.#{raw_body}")
    end

    # Builds a header value; handy for tests of your own handlers.
    def signature_header(raw_body, secret, timestamp: Time.now.to_i)
      "t=#{timestamp},v1=#{sign(raw_body, secret, timestamp)}"
    end

    def secure_compare(left, right)
      left.bytesize == right.bytesize && OpenSSL.fixed_length_secure_compare(left, right)
    end
  end
end
