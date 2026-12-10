# frozen_string_literal: true

require "json"

RSpec.describe Restorehub::Client do
  let(:sleeps) { [] }
  let(:client) { described_class.new(api_key: "rh_test", sleeper: ->(s) { sleeps << s }) }

  it "covers every operation in openapi.json" do
    spec = JSON.parse(File.read(File.expand_path("../openapi/openapi.json", __dir__)))
    count = spec["paths"].sum { |_, item| item.keys.count { |k| %w[get post put patch delete].include?(k) } }
    expect(count).to eq(182)
    expect(Restorehub::Resources::OPERATION_COUNT).to eq(182)
    defined = Restorehub::Resources::NAMESPACES.sum do |ns|
      client.public_send(ns).class.public_instance_methods(false).size
    end
    expect(defined).to eq(182)
  end

  it "keeps generated.rb in sync with the spec" do
    expect(system(RbConfig.ruby, File.expand_path("../script/generate", __dir__), "--check", out: File::NULL))
      .to be(true)
  end

  it "sends auth, encodes path params and query" do
    reqs = stub_responses({ body: '{"data":[]}' })
    expect(client.members.list("a/b", { limit: 5, page: nil })).to eq("data" => [])
    expect(reqs[0][:method]).to eq("GET")
    expect(reqs[0][:path]).to eq("/api/v1/servers/a%2Fb/members?limit=5")
    expect(reqs[0][:headers]["authorization"]).to eq(["Bearer rh_test"])
  end

  it "sends JSON bodies plus query for bodied operations" do
    reqs = stub_responses({ status: 201, body: '{"ok":true}' })
    client.server_config.update_widget("s1", { isEnabled: true }, query: { dryRun: 1 })
    expect(reqs[0]).to include(method: "PUT", path: "/api/v1/servers/s1/widget?dryRun=1", body: '{"isEnabled":true}')
  end

  it "does not send auth to public endpoints" do
    reqs = stub_responses({ body: "{}" })
    described_class.new(api_key: nil).public.openapi_spec
    expect(reqs[0][:headers]).not_to have_key("authorization")
  end

  it "retries GET on 5xx with backoff then succeeds" do
    stub_responses({ status: 502, body: "{}" }, { status: 503, body: "{}" }, { body: '{"ok":1}' })
    expect(client.servers.list).to eq("ok" => 1)
    expect(sleeps.size).to eq(2)
  end

  it "does not retry POST on 5xx by default" do
    stub_responses({ status: 500, body: '{"error":"boom"}' })
    expect { client.backups.create("s1", {}) }.to raise_error(Restorehub::ServerError, /boom/)
    expect(sleeps).to be_empty
  end

  it "does not retry PUT on 503" do
    stub_responses({ status: 503, body: "{}" })
    expect { client.servers.update("s1", {}) }.to raise_error(Restorehub::ServerError)
    expect(sleeps).to be_empty
  end

  it "retries GET on 503" do
    stub_responses({ status: 503, body: "{}" }, { body: "{}" })
    client.servers.get("s1")
    expect(sleeps.size).to eq(1)
  end

  it "retries POST on 429 with Retry-After" do
    reqs = stub_responses({ status: 429, body: '{"error":"slow","code":"RATE_LIMITED"}', headers: { "Retry-After" => "1" } },
                          { status: 201, body: "{}" })
    client.backups.create("s1", {})
    expect([sleeps, reqs.size]).to eq([[1.0], 2])
  end

  it "does not retry DELETE on connection errors" do
    allow(Net::HTTP).to receive(:start).and_raise(Errno::ECONNRESET)
    expect { client.servers.delete("s1") }.to raise_error(Restorehub::ConnectionError)
    expect(sleeps).to be_empty
  end

  it "honors Retry-After on 429" do
    stub_responses({ status: 429, body: '{"error":"slow","code":"RATE_LIMITED"}', headers: { "Retry-After" => "2" } },
                   { body: "{}" })
    client.servers.get("s1")
    expect(sleeps).to eq([2.0])
  end

  it "gives up after max_retries" do
    stub_responses(*Array.new(4) { { status: 503, body: "{}" } })
    expect { client.servers.list }.to raise_error(Restorehub::ServerError)
    expect(sleeps.size).to eq(3)
  end

  it "does not retry plan gates and exposes their fields" do
    body = { error: "Server limit reached (1/1).", code: "MAX_SERVERS_REACHED",
             limit: { name: "maxServers", value: 1, current: 1 }, plan: "FREE", planSource: "account",
             requiredPlan: "STARTER", upgradeUrl: "https://restorehub.net/pricing" }
    stub_responses({ status: 403, body: JSON.generate(body) })
    expect { client.servers.create({ guildId: "1" }) }.to raise_error(Restorehub::PlanLimitError) { |e|
      expect(e).to be_a(Restorehub::PermissionDeniedError)
      expect([e.code, e.plan, e.required_plan, e.limit["value"], e.upgrade_url, e.plan_error?])
        .to eq(["MAX_SERVERS_REACHED", "FREE", "STARTER", 1, "https://restorehub.net/pricing", true])
    }
    expect(sleeps).to be_empty
  end

  it "raises RateLimitError without sleeping when retryAfter exceeds max_retry_wait" do
    stub_responses({ status: 429, body: '{"error":"cool","code":"PULL_COOLDOWN_ACTIVE","retryAfter":600,' \
                                        '"upgradeUrl":"https://restorehub.net/pricing"}' })
    expect { client.members.pull("s1", {}) }.to raise_error(Restorehub::RateLimitError) { |e|
      expect(e.retry_after).to eq(600.0)
    }
    expect(sleeps).to be_empty
  end

  {
    400 => Restorehub::BadRequestError, 401 => Restorehub::AuthenticationError,
    403 => Restorehub::PermissionDeniedError, 404 => Restorehub::NotFoundError, 409 => Restorehub::ConflictError
  }.each do |status, klass|
    it "maps #{status} to #{klass}" do
      stub_responses({ status: status, body: '{"error":"nope","details":{"requiredScope":"servers:read"}}' })
      expect { client.servers.list }.to raise_error(klass) { |e| expect(e.required_scope).to eq("servers:read") }
    end
  end

  it "retries connection errors on GET then raises ConnectionError" do
    allow(Net::HTTP).to receive(:start).and_raise(Errno::ECONNRESET)
    expect { client.servers.list }.to raise_error(Restorehub::ConnectionError)
    expect(sleeps.size).to eq(3)
  end

  it "auto-paginates with nextCursor" do
    reqs = stub_responses({ body: '{"items":[1,2],"nextCursor":"c2"}' }, { body: '{"items":[3],"nextCursor":null}' })
    expect(client.paginate(client.members, :list_pulls, "s1", source: "widget").to_a).to eq([1, 2, 3])
    expect(reqs[1][:path]).to eq("/api/v1/servers/s1/pulls?source=widget&cursor=c2")
  end

  it "auto-paginates page-numbered lists" do
    stub_responses({ body: '{"data":[1],"pagination":{"page":1,"totalPages":2}}' },
                   { body: '{"data":[2],"pagination":{"page":2,"totalPages":2}}' })
    expect(client.paginate(client.servers, :list).to_a).to eq([1, 2])
  end

  it "sends multipart when a body value is an IO" do
    reqs = stub_responses({ body: "{}" })
    client.upload.create({ file: StringIO.new("png") })
    expect(reqs[0][:headers]["content-type"].first).to start_with("multipart/form-data")
  end
end
