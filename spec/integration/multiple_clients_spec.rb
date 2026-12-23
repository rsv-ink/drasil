# frozen_string_literal: true

module OtherApi
  class RawParser < Drasil::Parser
    def parse
      [@response, {}]
    end
  end

  V1 = Drasil::Client.new(name: :other_v1, base_url: 'https://other.example.com/v1',
                          headers: { 'X-Api-Key' => 'other-key' }, default_parser: RawParser)
  V2 = Drasil::Client.new(name: :other_v2, base_url: 'https://other.example.com/v2', default_parser: RawParser)

  class Base < Drasil::Base
    self.drasil_client = V1
  end

  class Author < Base
    uri 'authors/(:id)'

    # Resources irmãos são referenciados pela constante, como em qualquer model.
    def documents
      Document.where(author_id: id).to_a
    end

    def self.documents_of_kind(kind)
      Document.where(kind: kind).to_a
    end
  end

  class Document < Base
    self.drasil_client = V2
    uri 'documents/(:id)'
  end
end

RSpec.describe 'Several clients in the same process' do
  it 'sends each resource to its own API, with its own headers' do
    ours = stub_request(:get, api('/users/1'))
           .with(headers: { 'Authorization' => 'Bearer client-token' })
           .to_return(json(data: { id: 1 }))
    theirs = stub_request(:get, 'https://other.example.com/v1/authors/1')
             .with(headers: { 'X-Api-Key' => 'other-key' })
             .to_return(json(id: 1))

    TestApi::User.find(1)
    OtherApi::Author.find(1)

    expect(ours).to have_been_requested
    expect(theirs).to have_been_requested
    expect(a_request(:get, 'https://other.example.com/v1/authors/1')
      .with { |request| request.headers.key?('Authorization') }).not_to have_been_made
  end

  it 'lets one subclass talk to another client (another API version)' do
    stub_request(:get, 'https://other.example.com/v1/authors/1').to_return(json(id: 1))
    documents = stub_request(:get, 'https://other.example.com/v2/documents?author_id=1').to_return(json([{ id: 3 }]))

    expect(OtherApi::Author.find(1).documents.map(&:id)).to eq([3])
    expect(documents).to have_been_requested
  end

  it 'keeps the client binding on subclasses and leaves siblings alone' do
    expect(OtherApi::Author.drasil_client).to be(OtherApi::V1)
    expect(OtherApi::Document.drasil_client).to be(OtherApi::V2)
    expect(OtherApi::Base.drasil_client).to be(OtherApi::V1)
    expect(Drasil::Base.drasil_client).to be_nil
  end

  it 'does not carry the scope of one resource into another' do
    request = stub_request(:get, 'https://other.example.com/v2/documents?kind=rg').to_return(json([]))

    # Chamado por dentro de uma relation, o método roda com o escopo de Author ativo.
    OtherApi::Author.where(status: 'active').documents_of_kind('rg')

    expect(request).to have_been_requested
  end

  it 'uses each client parser table' do
    stub_request(:get, api('/users/1')).to_return(json(data: { id: 1, name: 'envelope' }))
    stub_request(:get, 'https://other.example.com/v1/authors/1').to_return(json(data: { id: 1 }, id: 2))

    expect(TestApi::User.find(1).name).to eq('envelope')
    expect(OtherApi::Author.find(1).id).to eq(2)
  end

  it 'serves concurrent requests from several threads to the right API' do
    stub_request(:get, %r{api\.example\.com/v1/users/\d+}).to_return { |r| json(data: { id: r.uri.path[/\d+\z/].to_i }) }
    stub_request(:get, %r{other\.example\.com/v1/authors/\d+})
      .to_return { |r| json(id: r.uri.path[/\d+\z/].to_i + 1000) }

    results = Array.new(8) do |i|
      Thread.new { [TestApi::User.find(i + 1).id, OtherApi::Author.find(i + 1).id] }
    end.map(&:value)

    expect(results).to eq(Array.new(8) { |i| [i + 1, i + 1001] })
  end
end
