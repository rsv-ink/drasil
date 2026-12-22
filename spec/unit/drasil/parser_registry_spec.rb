# frozen_string_literal: true

RSpec.describe Drasil::ParserRegistry do
  subject(:registry) { described_class.new }

  let(:parsers) { Hash.new { |hash, key| hash[key] = Class.new(Drasil::Parser) } }

  def url(path)
    "https://api.example.com/v1/marketplaces/abc/#{path}"
  end

  it 'prefers more segments, whatever the registration order' do
    registry.add('sellers', parsers[:list])
    registry.add('sellers/:id/balances', parsers[:balances])
    registry.add('sellers/:id/balances/history', parsers[:history])
    registry.add('sellers/:id', parsers[:one])

    expect(registry.find(url('sellers'))).to be(parsers[:list])
    expect(registry.find(url('sellers/1'))).to be(parsers[:one])
    expect(registry.find(url('sellers/1/balances'))).to be(parsers[:balances])
    expect(registry.find(url('sellers/1/balances/history'))).to be(parsers[:history])
  end

  it 'prefers a literal segment over a parameter' do
    registry.add('sellers/:id', parsers[:one])
    registry.add('sellers/search', parsers[:search])

    expect(registry.find(url('sellers/search'))).to be(parsers[:search])
    expect(registry.find(url('sellers/9'))).to be(parsers[:one])
  end

  it 'keeps registration order on a tie' do
    registry.add('sellers/:id', parsers[:first])
    registry.add('buyers/:id', parsers[:second])

    expect(registry.find(url('sellers/1/buyers/2'))).to be(parsers[:first])
  end

  it 'falls back to the default parser, and raises without one' do
    registry.add('sellers', parsers[:list])

    expect { registry.find(url('buyers')) }.to raise_error(Drasil::ParserNotFoundError)

    registry.default = parsers[:default]
    expect(registry.find(url('buyers'))).to be(parsers[:default])
    expect(registry.find(url('sellers'))).to be(parsers[:list])
  end

  it 'refuses to replace a parser silently, and treats :names as the same path' do
    registry.add('sellers/:id', parsers[:one])

    expect(registry.add('/sellers/:seller_id', parsers[:one])).to be(true)
    expect { registry.add('sellers/:seller_id', parsers[:other]) }
      .to raise_error(ArgumentError, /already handled/)
  end

  it 'only accepts Drasil::Parser subclasses' do
    expect { registry.add('sellers', nil) }.to raise_error(ArgumentError, /nil/)
    expect { registry.add('sellers', String) }.to raise_error(ArgumentError, /not a parser/)
    expect { registry.default = String }.to raise_error(ArgumentError, /not a parser/)
  end

  it 'lists parsers in registration order' do
    registry.add('sellers/:id', parsers[:one])
    registry.add('sellers', parsers[:list])

    expect(registry.to_h).to eq('sellers/:id' => parsers[:one], 'sellers' => parsers[:list])
  end

  it 'loses no registration when several threads register at once' do
    Array.new(20) { |i| Thread.new { registry.add("resource#{i}/:id", parsers[i]) } }.each(&:join)

    expect(registry.to_h.size).to eq(20)
    expect(registry.find(url('resource7/1'))).to be(parsers[7])
  end
end
