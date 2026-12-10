# frozen_string_literal: true

# Replaces Net::HTTP.start with a queue of canned responses. No network.
module StubHTTP
  FakeResponse = Struct.new(:code, :body, :headers) do
    def each_header(&) = headers.transform_keys(&:downcase).each(&)
  end

  def stub_responses(*responses)
    requests = []
    queue = responses.map { |r| FakeResponse.new(r.fetch(:status, 200).to_s, r[:body], r.fetch(:headers, {})) }
    allow(Net::HTTP).to receive(:start) do |host, port, **_opts, &block|
      http = Object.new
      http.define_singleton_method(:request) do |req|
        requests << { host: host, port: port, method: req.method, path: req.path, headers: req.to_hash,
                      body: req.body }
        queue.shift || raise("no stubbed response left")
      end
      block.call(http)
    end
    requests
  end
end
