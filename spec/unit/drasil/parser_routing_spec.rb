# frozen_string_literal: true

class RoutingGeneric < Drasil::Parser
  def parse
    [@response, {}]
  end
end

class RoutingSpecific < Drasil::Parser
  def parse
    [@response, {}]
  end
end

RSpec.describe 'Parser routing' do
  let(:context) { Drasil::Client.new(base_url: 'https://api.example.com').config }

  describe 'registering the same path twice' do
    it 'raises when the parser differs, instead of replacing it silently' do
      context.add_parser('/things/*', RoutingGeneric)

      expect { context.add_parser('/things/*', RoutingSpecific) }
        .to raise_error(ArgumentError, %r{"/things/\*" is already handled by RoutingGeneric})
      expect(context.find_parser('/things/1')).to eq(RoutingGeneric)
    end

    it 'is a no-op when the parser is the same' do
      context.add_parser('/things/*', RoutingGeneric)

      expect(context.add_parser('/things/*', RoutingGeneric)).to be(true)
    end
  end

  describe 'prefix matching' do
    # A pattern is a prefix on segment boundaries; specificity is what keeps a
    # short pattern from taking over a deeper endpoint.
    it 'lets a pattern match deeper paths when nothing more specific exists' do
      context.add_parser('sellers/:id/balances', RoutingGeneric)

      expect(context.find_parser('https://api.example.com/v1/sellers/1/balances/history')).to eq(RoutingGeneric)
    end

    it 'prefers the deeper pattern whatever the registration order' do
      context.add_parser('sellers', RoutingGeneric)
      context.add_parser('sellers/:id/balances', RoutingGeneric)
      context.add_parser('sellers/:id/balances/history', RoutingSpecific)

      expect(context.find_parser('https://api.example.com/v1/sellers/1/balances/history')).to eq(RoutingSpecific)
      expect(context.find_parser('https://api.example.com/v1/sellers/1/balances')).to eq(RoutingGeneric)
    end
  end

  describe Drasil::UrlPattern do
    it 'reuses compiled patterns' do
      expect(described_class.for('/cached/:id')).to equal(described_class.for('/cached/:id'))
    end

    it 'does not cache invalid patterns' do
      expect { described_class.for('') }.to raise_error(ArgumentError)
    end

    it 'orders by segments, then wildcards, then length, then registration' do
      parsers = { '/a' => 1, '/a/:id' => 2, '/a/*' => 3, '/a/b' => 4, '/a/:id/c' => 5 }

      expect(described_class.by_specificity(parsers).map(&:first)).to eq(['/a/:id/c', '/a/b', '/a/:id', '/a/*', '/a'])
    end
  end

  describe Drasil::JSONParser do
    it 'passes through a body another middleware already decoded' do
      context.add_parser('/things', RoutingGeneric)
      env = Faraday::Env.from(url: URI('https://api.example.com/things'), body: { id: 1 })

      described_class.new(nil, client: context.client).on_complete(env)

      expect(env.body).to eq(data: { id: 1 }, metadata: {}, errors: [])
    end
  end
end
