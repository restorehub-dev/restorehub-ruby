# frozen_string_literal: true

require "erb"

module Restorehub
  # Base class for generated resource namespaces (client.servers, client.backups, ...).
  class Namespace
    def initialize(client)
      @client = client
    end

    private

    def request(method, path, query: nil, body: nil, auth: true, options: nil)
      @client.request(method, path, query: query, body: body, auth: auth, **(options || {}))
    end

    def enc(value)
      ERB::Util.url_encode(value.to_s)
    end
  end
end
