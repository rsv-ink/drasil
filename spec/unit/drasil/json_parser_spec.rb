# frozen_string_literal: true

RSpec.describe Drasil::JSONParser do
  let(:parser) do
    Class.new(Drasil::Parser) do
      def parse
        [@response[:data], { page: @response[:page] }]
      end
    end
  end
  let(:client) { Drasil::Client.new(base_url: 'https://api.example.com', parsers: { 'users' => parser }) }
  let(:env_class) { Struct.new(:body, :url) }

  def run(body, client: self.client, url: 'https://api.example.com/users/1')
    env = env_class.new(body, URI(url))
    described_class.new(->(e) { e }, client: client).on_complete(env)
    env.body
  end

  it 'hands Spyke the data, metadata and errors keys' do
    expect(run({ data: { id: 1 }, page: 3 }.to_json)).to eq(data: { id: 1 }, metadata: { page: 3 }, errors: [])
  end

  it 'uses the global config when there is no client' do
    Drasil::Config.add_parser('users', parser)

    expect(run({ data: { id: 2 } }.to_json, client: nil)[:data]).to eq(id: 2)
  end

  it 'raises ParserNotFoundError when nothing matches' do
    expect { run({ data: {} }.to_json, url: 'https://api.example.com/accounts') }
      .to raise_error(Drasil::ParserNotFoundError, %r{/accounts})
    expect { run({ data: {} }.to_json, client: nil) }.to raise_error(Drasil::ParserNotFoundError)
  end

  it 'accepts an empty, blank or nil body without calling a parser' do
    ['', "  \n", nil].each do |body|
      expect(run(body, url: 'https://api.example.com/accounts')).to eq(data: nil, metadata: {}, errors: [])
    end
  end

  it 'passes along a body another middleware already decoded' do
    expect(run({ data: { id: 3 }, page: 1 })[:data]).to eq(id: 3)
  end

  it 'raises Drasil::ParsingError for malformed JSON' do
    expect { run('{not json') }.to raise_error(Drasil::ParsingError)
  end
end
