# frozen_string_literal: true

RSpec.describe Drasil::Client do
  let(:parser) { Class.new(Drasil::Parser) }
  let(:other_parser) { Class.new(Drasil::Parser) }

  it 'requires a base_url' do
    expect { described_class.new(base_url: '') }.to raise_error(ArgumentError, /base_url/)
    expect { described_class.new(base_url: nil) }.to raise_error(ArgumentError, /base_url/)
  end

  it 'rejects options it does not know, instead of ignoring them' do
    expect { described_class.new(base_url: 'https://x.example.com', time_out: 5) }
      .to raise_error(ArgumentError, /time_out/)
  end

  it 'registers parsers from the hash, from the block and afterwards' do
    client = described_class.new(base_url: 'https://x.example.com', parsers: { 'authors' => parser }) do |c|
      c.add_parser('readers', other_parser)
    end
    client.add_parser('authors/:id', other_parser)

    expect(client.find_parser('https://x.example.com/authors')).to be(parser)
    expect(client.find_parser('https://x.example.com/readers')).to be(other_parser)
    expect(client.find_parser('https://x.example.com/authors/1')).to be(other_parser)
    expect(client.parsers.keys).to eq(%w[authors readers authors/:id])
  end

  it 'uses default_parser for everything else' do
    client = described_class.new(base_url: 'https://x.example.com', default_parser: parser)

    expect(client.default_parser).to be(parser)
    expect(client.find_parser('https://x.example.com/anything/at/all')).to be(parser)
  end

  it 'validates default_parser' do
    expect { described_class.new(base_url: 'https://x.example.com', default_parser: String) }
      .to raise_error(ArgumentError, /not a parser/)
  end

  it 'sends its headers and is not affected by later changes to the hash it was given' do
    headers = { 'Authorization' => 'Bearer one' }
    client = described_class.new(base_url: 'https://x.example.com', headers: headers, default_parser: parser)
    headers['Authorization'] = 'Bearer two'
    headers['X-Late'] = '1'

    expect(client.connection.headers['Authorization']).to eq('Bearer one')
    expect(client.connection.headers).not_to have_key('X-Late')
  end

  it 'passes ssl and proxy options to the connection' do
    client = described_class.new(
      base_url: 'https://x.example.com',
      ssl_options: { verify: true, ca_file: '/etc/ssl/ca.pem' },
      proxy_options: { uri: 'http://proxy.example.com:8080' }
    )

    expect(client.connection.ssl.verify).to be(true)
    expect(client.connection.ssl.ca_file).to eq('/etc/ssl/ca.pem')
    expect(client.connection.proxy.uri.to_s).to eq('http://proxy.example.com:8080')
  end

  it 'verifies TLS certificates unless told otherwise' do
    expect(described_class.new(base_url: 'https://x.example.com').connection.ssl.verify?).to be(true)
  end

  describe 'credentials in base_url' do
    it 'refuses user:password@, without repeating the URL in the message' do
      expect { described_class.new(base_url: 'https://user:p4ss@x.example.com/v1') }
        .to raise_error(ArgumentError) { |error| expect(error.message).not_to include('p4ss') }
    end
  end

  describe '#inspect and #as_json' do
    let(:client) do
      described_class.new(
        name: :library,
        base_url: 'https://x.example.com/v1?api_key=k3y@host',
        headers: { 'Authorization' => 'Bearer s3cret' }
      )
    end

    it 'shows name and base_url, and never headers or the query string' do
      expect(client.inspect).to eq('#<Drasil::Client name=:library base_url="https://x.example.com/v1">')
    end

    it 'serializes to the same two fields' do
      expect(client.to_json).to eq('{"name":"library","base_url":"https://x.example.com/v1"}')
    end
  end
end
