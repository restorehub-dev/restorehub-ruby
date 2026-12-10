# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Restorehub
  # Entry point. Every API tag is a namespace: client.servers.list,
  # client.backups.create(server_id, { ... }), client.members.mass_verify(...).
  class Client
    DEFAULT_BASE_URL = "https://api.restorehub.net"
    IDEMPOTENT = %i[get head put delete options].freeze

    attr_reader :base_url, :max_retries

    # api_key:         "rh_..." (defaults to ENV["RESTOREHUB_API_KEY"])
    # max_retries:     retries on 429, 5xx and connection errors (default 3)
    # retry_non_idempotent: also retry POST/PATCH on 5xx and connection errors.
    #                  Off by default: most writes are not idempotent (see AGENTS.md).
    # max_retry_wait:  give up instead of sleeping when Retry-After exceeds this (seconds)
    def initialize(api_key: ENV.fetch("RESTOREHUB_API_KEY", nil), base_url: DEFAULT_BASE_URL,
                   timeout: 60, max_retries: 3, retry_non_idempotent: false, max_retry_wait: 60,
                   sleeper: ->(seconds) { sleep(seconds) })
      @api_key = api_key
      @base_url = base_url.chomp("/")
      @timeout = timeout
      @max_retries = max_retries
      @retry_non_idempotent = retry_non_idempotent
      @max_retry_wait = max_retry_wait
      @sleeper = sleeper
      @namespaces = {}
    end

    Resources::NAMESPACES.each do |name|
      klass = Resources.const_get(name.to_s.split("_").map(&:capitalize).join)
      define_method(name) { @namespaces[name] ||= klass.new(self) }
    end

    def inspect = "#<#{self.class} base_url=#{@base_url.inspect}>"

    # Iterates every item of a list endpoint, following `nextCursor` (or page
    # numbers when the response carries `page`/`totalPages`). Returns an Enumerator.
    #
    #   client.paginate(client.members, :list_pulls, server_id, source: "widget").each { |p| ... }
    def paginate(namespace, method_name, *path_args, **query)
      Enumerator.new do |yielder|
        params = query.transform_keys(&:to_s)
        loop do
          page = namespace.public_send(method_name, *path_args, params)
          items, next_params = Pagination.step(page, params)
          items.each { |item| yielder << item }
          break unless next_params

          params = next_params
        end
      end
    end

    # Low-level call. Returns the parsed JSON body (or the raw string / nil).
    def request(method, path, query: nil, body: nil, auth: true, headers: {})
      uri = build_uri(path, query)
      attempt = 0
      loop do
        begin
          response = perform(method, uri, body, auth, headers)
        rescue Timeout::Error, IOError, SystemCallError, OpenSSL::SSL::SSLError, SocketError => e
          raise ConnectionError, "#{e.class}: #{e.message}" unless retry_connection?(method, attempt)

          @sleeper.call(backoff(attempt))
          attempt += 1
          next
        end

        status = response.code.to_i
        parsed = parse(response)
        return parsed if status.between?(200, 299)

        error = APIError.from_response(status, parsed, response.each_header.to_h)
        wait = retry_wait(method, error, attempt)
        raise error unless wait

        @sleeper.call(wait)
        attempt += 1
      end
    end

    private

    def build_uri(path, query)
      uri = URI.parse(@base_url + path)
      pairs = (query || {}).compact.flat_map do |k, v|
        Array(v).map { |item| [k.to_s, item.to_s] }
      end
      uri.query = URI.encode_www_form(pairs) unless pairs.empty?
      uri
    end

    def perform(method, uri, body, auth, extra_headers)
      req = Net::HTTPGenericRequest.new(method.to_s.upcase, !body.nil?, true, uri.request_uri)
      req["Accept"] = "application/json"
      req["User-Agent"] = "restorehub-ruby/#{VERSION} ruby/#{RUBY_VERSION}"
      if auth
        raise AuthenticationError.new(status: 401, body: { "error" => "No API key configured" }) unless @api_key

        req["Authorization"] = "Bearer #{@api_key}"
      end
      encode_body(req, body)
      extra_headers.each { |k, v| req[k] = v }
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                          open_timeout: @timeout, read_timeout: @timeout) do |http|
        http.request(req)
      end
    end

    def encode_body(req, body)
      return if body.nil?

      if body.is_a?(Hash) && body.values.any? { |v| v.respond_to?(:read) }
        # multipart/form-data, e.g. client.upload.create({ file: File.open("logo.png") })
        req.set_form(body.map { |k, v| [k.to_s, v] }, "multipart/form-data")
      else
        req["Content-Type"] = "application/json"
        req.body = body.is_a?(String) ? body : JSON.generate(body)
      end
    end

    def parse(response)
      text = response.body
      return nil if text.nil? || text.empty?

      JSON.parse(text)
    rescue JSON::ParserError
      text
    end

    def retry_connection?(method, attempt)
      attempt < @max_retries && (IDEMPOTENT.include?(method) || @retry_non_idempotent)
    end

    # nil = don't retry. A 429 was rejected before doing anything, so it is retried
    # for every method; plan gates (upgradeUrl without retryAfter) are not.
    def retry_wait(method, error, attempt)
      return nil if attempt >= @max_retries

      case error
      when RateLimitError
        return nil if error.plan_error? && error.retry_after.nil?

        wait = error.retry_after || backoff(attempt)
        wait <= @max_retry_wait ? wait : nil
      when ServerError
        backoff(attempt) if IDEMPOTENT.include?(method) || @retry_non_idempotent
      end
    end

    def backoff(attempt)
      [0.5 * (2**attempt), 8].min + (rand * 0.25)
    end
  end

  # Response-shape handling for Client#paginate.
  module Pagination
    module_function

    # Returns [items, next_params or nil].
    def step(page, params)
      return [Array(page), nil] unless page.is_a?(Hash)

      data = page["data"].is_a?(Hash) ? page["data"] : page
      items = data["items"] || (page["data"].is_a?(Array) ? page["data"] : nil) || first_array(data)
      cursor = data["nextCursor"] || page["nextCursor"]
      return [items, params.merge("cursor" => cursor)] if cursor && !cursor.to_s.empty?

      meta = data["pagination"] || data
      if meta["page"] && meta["totalPages"] && meta["page"].to_i < meta["totalPages"].to_i && !items.empty?
        return [items, params.merge("page" => meta["page"].to_i + 1)]
      end

      [items, nil]
    end

    # shortcut: list endpoints with an unnamed array key are matched by the first array; add the key if shapes vary
    def first_array(hash)
      hash.values.find { |v| v.is_a?(Array) } || []
    end
  end
end
