# frozen_string_literal: true

RSpec.describe Drasil::UrlPattern do
  def match?(pattern, url)
    described_class.new(pattern).match?(url)
  end

  [
    ['authors',              '/v1/authors',                               true],
    ['authors',              'https://api.example.com/v1/authors?page=2', true],
    ['/authors',             '/v1/authors/1/books',                    true],
    ['authors',              '/v1/authors_archive',                       false],
    ['authors',              '/v1/coauthors',                             false],
    ['authors/:id',          '/v1/authors/1',                             true],
    ['authors/:id',          '/v1/authors',                               false],
    ['authors/:id/books', '/v1/authors/1/books',                    true],
    ['authors/:id/books', '/v1/authors/1',                             false],
    ['authors/:id/books', '/v1/authors/1/2/books',                  false],
    ['users:search',         '/v1/users:search',                          true],
    ['users:search',         '/v1/users/search',                          false],
    ['reports(v2)',          '/reports(v2)',                              true],
    ['a.b',                  '/axb',                                      false]
  ].each do |pattern, url, expected|
    it "#{pattern.inspect} #{expected ? 'matches' : 'does not match'} #{url}" do
      expect(match?(pattern, url)).to be(expected)
    end
  end

  it 'ignores host, query string and fragment' do
    expect(match?('authors', 'https://authors.example.com/v1/readers?next=/authors#authors')).to be(false)
  end

  it 'rejects a blank pattern' do
    expect { described_class.new('') }.to raise_error(ArgumentError, /blank/)
    expect { described_class.new('/') }.to raise_error(ArgumentError, /blank/)
    expect { described_class.new(nil) }.to raise_error(ArgumentError, /blank/)
  end

  it 'rejects wildcards, pointing to the alternatives' do
    expect { described_class.new('/users/*') }.to raise_error(ArgumentError, /default_parser/)
  end

  it 'matches a long hostile path in linear time' do
    pattern = described_class.new('a/:x/b/:y/c')
    path = "/#{'a/' * 20_000}"

    expect { Timeout.timeout(1) { pattern.match?(path) } }.not_to raise_error
  end
end
