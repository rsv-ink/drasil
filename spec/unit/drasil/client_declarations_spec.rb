# frozen_string_literal: true

class DeclParser < Drasil::Parser
  def parse
    [@response, {}]
  end
end

class DeclOtherParser < Drasil::Parser
  def parse
    [@response, {}]
  end
end

class DeclSeller < Drasil::Base
  uri 'sellers/(:id)'
end

class DeclBuyer < Drasil::Base
  uri 'buyers/(:id)'
end

class DeclClient < Drasil::Client
  resource :sellers, 'DeclSeller', parser: 'DeclParser', parser_path: '/sellers/*'
  parser '/buyers/*', DeclParser
end

class DeclChildClient < DeclClient
  resource :buyers, DeclBuyer
end

RSpec.describe Drasil::Client do
  describe 'class-level declarations' do
    it 'registers the declared resources and parsers on every instance' do
      client = DeclClient.new(base_url: 'https://api.example.com')

      expect(client.sellers.superclass).to eq(DeclSeller)
      expect(client.config.find_parser('/sellers/1')).to eq(DeclParser)
      expect(client.config.find_parser('/buyers/1')).to eq(DeclParser)
    end

    it 'gives each instance its own scoped classes' do
      first = DeclClient.new(base_url: 'https://a.example.com')
      second = DeclClient.new(base_url: 'https://b.example.com')

      expect(first.sellers).not_to equal(second.sellers)
      expect(first.sellers.connection.url_prefix.to_s).to eq('https://a.example.com/')
      expect(second.sellers.connection.url_prefix.to_s).to eq('https://b.example.com/')
    end

    it 'inherits declarations without leaking them back to the parent' do
      expect(DeclChildClient.new(base_url: 'https://api.example.com').config.resource_names).to eq(%i[sellers buyers])
      expect(DeclClient.new(base_url: 'https://api.example.com').config.resource_names).to eq(%i[sellers])
      expect(described_class.declarations).to be_empty
    end

    it 'still accepts the configuration block' do
      client = DeclClient.new(base_url: 'https://api.example.com') { |config| config.add_parser('/extra', DeclOtherParser) }

      expect(client.config.find_parser('/extra')).to eq(DeclOtherParser)
    end
  end

  describe 'resource names' do
    let(:client) { described_class.new(base_url: 'https://api.example.com') }

    it 'rejects a name that is already a method of the client' do
      %i[config connection name register_resource with_headers class send].each do |name|
        expect { client.register_resource(name, DeclSeller) }
          .to raise_error(ArgumentError, /already a method of Drasil::Client/)
      end
    end

    it 'accepts names that only collide with private Kernel methods' do
      client.register_resource(:select, DeclSeller)

      expect(client.select.superclass).to eq(DeclSeller)
    end

    it 'keeps re-registration idempotent' do
      first = client.register_resource(:sellers, DeclSeller)

      expect(client.register_resource(:sellers, DeclSeller)).to equal(first)
    end
  end

  describe 'settings after the connection is built' do
    let(:client) { described_class.new(base_url: 'https://api.example.com', headers: { 'X-A' => '1' }) }

    it 'raises on every connection setting instead of ignoring the change' do
      {
        base_url: 'https://b.example.com', headers: {}, ssl_options: {}, proxy_options: {}, timeout: 1, open_timeout: 1
      }.each do |setting, value|
        expect { client.config.public_send("#{setting}=", value) }
          .to raise_error(Drasil::ConfigurationError, /Cannot change #{setting}/)
      end
    end

    it 'freezes the headers and middlewares it was built from' do
      expect(client.config.headers).to be_frozen
      expect(client.config.middlewares).to be_frozen
    end

    it "does not alias the caller's headers hash" do
      headers = { 'X-A' => '1' }
      client = described_class.new(base_url: 'https://api.example.com', headers: headers)
      headers['X-A'] = '2'

      expect(client.config.headers).to eq('X-A' => '1')
      expect(client.connection.headers['X-A']).to eq('1')
    end

    it 'allows the same settings inside the block' do
      client = described_class.new(base_url: 'https://api.example.com') do |config|
        config.headers = { 'X-B' => '2' }
        config.timeout = 7
      end

      expect(client.connection.headers['X-B']).to eq('2')
      expect(client.connection.options.timeout).to eq(7)
    end

    it 'keeps request-time settings and registries open' do
      client.config.page_query_name = :p
      client.config.add_parser('/late', DeclParser)

      expect(client.register_resource(:sellers, DeclSeller).page(2).params).to eq(p: 2)
      expect(client.config.find_parser('/late')).to eq(DeclParser)
    end
  end

  describe '#name' do
    it 'defaults to nil and keeps what was given' do
      expect(described_class.new(base_url: 'https://api.example.com').name).to be_nil
      expect(described_class.new(base_url: 'https://api.example.com', name: :payments).name).to eq(:payments)
    end
  end
end
