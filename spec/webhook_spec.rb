# frozen_string_literal: true

RSpec.describe Restorehub::Webhook do
  let(:secret) { "whsec_test" }
  let(:body) { '{"id":"evt_1","type":"member.verified","data":{}}' }
  let(:now) { 1_700_000_000 }
  let(:header) { described_class.signature_header(body, secret, timestamp: now) }

  it "matches the documented HMAC" do
    expected = OpenSSL::HMAC.hexdigest("SHA256", secret, "#{now}.#{body}")
    expect(header).to eq("t=#{now},v1=#{expected}")
  end

  it "accepts a valid signature" do
    expect(described_class.verify(body, header, secret, now: now + 10)).to be(true)
  end

  it "rejects a tampered body, wrong secret and garbage headers" do
    expect(described_class.verify("#{body} ", header, secret, now: now)).to be(false)
    expect(described_class.verify(body, header, "other", now: now)).to be(false)
    expect(described_class.verify(body, "nonsense", secret, now: now)).to be(false)
    expect(described_class.verify(body, nil, secret, now: now)).to be(false)
    expect(described_class.verify(body, "t=#{now},v1=abc", secret, now: now)).to be(false)
  end

  it "enforces the 300s default tolerance in both directions" do
    expect(described_class.verify(body, header, secret, now: now + 300)).to be(true)
    expect(described_class.verify(body, header, secret, now: now + 301)).to be(false)
    expect(described_class.verify(body, header, secret, now: now - 301)).to be(false)
    expect(described_class.verify(body, header, secret, now: now + 1000, tolerance: 2000)).to be(true)
  end

  it "raises with a reason from verify!" do
    expect { described_class.verify!(body, header, secret, now: now + 999) }
      .to raise_error(Restorehub::SignatureVerificationError, /tolerance/)
    expect { described_class.verify!(body, header, "", now: now) }
      .to raise_error(Restorehub::SignatureVerificationError, /secret/)
  end

  it "constructs the event" do
    fresh = described_class.signature_header(body, secret)
    expect(described_class.construct_event(body, fresh, secret)["id"]).to eq("evt_1")
  end
end
