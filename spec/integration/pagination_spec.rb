# frozen_string_literal: true

RSpec.describe 'Pagination' do
  it 'uses :page and :per_page unless the client says otherwise' do
    request = stub_request(:get, api('/users?page=2&per_page=20')).to_return(json(data: []))

    TestApi::User.all.page(2).per_page(20).to_a

    expect(request).to have_been_requested
  end

  it 'uses the query parameter names of the client' do
    client = Drasil::Client.new(base_url: 'https://p.example.com', default_parser: TestApi::EnvelopeParser,
                                page_query_name: :pg, per_page_query_name: :limit)
    resource = Class.new(Drasil::Base) do
      self.drasil_client = client
      uri 'things/(:id)'
      def self.name = 'Thing'
    end
    request = stub_request(:get, 'https://p.example.com/things?pg=3&limit=10').to_return(json(data: []))

    resource.page(3).per_page(10).to_a

    expect(request).to have_been_requested
  end

  describe 'metadata from the parser' do
    def relation_for(metadata)
      stub_request(:get, api('/users')).to_return(json(data: [{ id: 1 }], **metadata))
      TestApi::User.all
    end

    it 'exposes total_pages and current_page' do
      relation = relation_for(page: 2, total_pages: 5)

      expect(relation.current_page).to eq(2)
      expect(relation.total_pages).to eq(5)
      expect(relation.next_page?).to be(true)
    end

    it 'reports no next page on the last one' do
      expect(relation_for(page: 5, total_pages: 5).next_page?).to be(false)
    end

    it 'falls back to has_more when the API has no total' do
      expect(relation_for(has_more: true).next_page?).to be(true)
      expect(relation_for(has_more: false).next_page?).to be(false)
    end

    it 'answers false, instead of raising, when the parser gives nothing' do
      expect(relation_for({}).next_page?).to be(false)
      expect(relation_for({}).total_pages).to be_nil
    end
  end
end
