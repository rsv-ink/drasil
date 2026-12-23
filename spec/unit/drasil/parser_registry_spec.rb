# frozen_string_literal: true

RSpec.describe Drasil::ParserRegistry do
  subject(:registry) { described_class.new }

  let(:parsers) { Hash.new { |hash, key| hash[key] = Class.new(Drasil::Parser) } }

  def url(path)
    "https://api.example.com/v1/marketplaces/abc/#{path}"
  end

  it 'prefers more segments, whatever the registration order' do
    registry.add('authors', parsers[:list])
    registry.add('authors/:id/books', parsers[:books])
    registry.add('authors/:id/books/history', parsers[:history])
    registry.add('authors/:id', parsers[:one])

    expect(registry.find(url('authors'))).to be(parsers[:list])
    expect(registry.find(url('authors/1'))).to be(parsers[:one])
    expect(registry.find(url('authors/1/books'))).to be(parsers[:books])
    expect(registry.find(url('authors/1/books/history'))).to be(parsers[:history])
  end

  it 'prefers a literal segment over a parameter' do
    registry.add('authors/:id', parsers[:one])
    registry.add('authors/search', parsers[:search])

    expect(registry.find(url('authors/search'))).to be(parsers[:search])
    expect(registry.find(url('authors/9'))).to be(parsers[:one])
  end

  it 'keeps registration order on a tie' do
    registry.add('authors/:id', parsers[:first])
    registry.add('readers/:id', parsers[:second])

    expect(registry.find(url('authors/1/readers/2'))).to be(parsers[:first])
  end

  it 'falls back to the default parser, and raises without one' do
    registry.add('authors', parsers[:list])

    expect { registry.find(url('readers')) }.to raise_error(Drasil::ParserNotFoundError)

    registry.default = parsers[:default]
    expect(registry.find(url('readers'))).to be(parsers[:default])
    expect(registry.find(url('authors'))).to be(parsers[:list])
  end

  it 'refuses to replace a parser silently, and treats :names as the same path' do
    registry.add('authors/:id', parsers[:one])

    expect(registry.add('/authors/:author_id', parsers[:one])).to be(true)
    expect { registry.add('authors/:author_id', parsers[:other]) }
      .to raise_error(ArgumentError, /already handled/)
  end

  it 'only accepts Drasil::Parser subclasses' do
    expect { registry.add('authors', nil) }.to raise_error(ArgumentError, /nil/)
    expect { registry.add('authors', String) }.to raise_error(ArgumentError, /not a parser/)
    expect { registry.default = String }.to raise_error(ArgumentError, /not a parser/)
  end

  it 'lists parsers in registration order' do
    registry.add('authors/:id', parsers[:one])
    registry.add('authors', parsers[:list])

    expect(registry.to_h).to eq('authors/:id' => parsers[:one], 'authors' => parsers[:list])
  end

  it 'loses no registration when several threads register at once' do
    Array.new(20) { |i| Thread.new { registry.add("resource#{i}/:id", parsers[i]) } }.each(&:join)

    expect(registry.to_h.size).to eq(20)
    expect(registry.find(url('resource7/1'))).to be(parsers[7])
  end
end
