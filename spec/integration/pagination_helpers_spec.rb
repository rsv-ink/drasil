# frozen_string_literal: true

# Passes through whatever pagination keys the API sent, nothing more
class PageHelperParser < Drasil::Parser
  def parse
    [@response[:data], @response.slice(:page, :total_pages, :has_more)]
  end
end

class PageHelperItem < Drasil::Base
  uri 'items/(:id)'
  attributes :id
end

RSpec.describe 'Pagination helpers', type: :integration do
  let(:items) do
    client = Drasil::Client.new(base_url: 'https://api.example.com', per_page_query_name: :limit) do |config|
      config.add_parser('/items', PageHelperParser)
    end
    client.register_resource(:items, PageHelperItem)
  end

  def stub_page(query, body)
    stub_request(:get, 'https://api.example.com/items').with(query: query).to_return(status: 200, body: body.to_json)
  end

  describe '#next_page?' do
    it 'compares page and total_pages' do
      stub_page({ page: '1' }, data: [], page: 1, total_pages: 2)
      stub_page({ page: '2' }, data: [], page: 2, total_pages: 2)

      expect(items.page(1).next_page?).to be(true)
      expect(items.page(2).next_page?).to be(false)
    end

    it 'does not raise when the parser gives no total_pages' do
      stub_page({ page: '1' }, data: [], page: 1)

      expect(items.page(1).next_page?).to be(false)
      expect(items.page(1).total_pages).to be_nil
    end

    it 'falls back to has_more' do
      stub_page({ page: '1' }, data: [], has_more: true)
      stub_page({ page: '2' }, data: [], has_more: false)

      expect(items.page(1).next_page?).to be(true)
      expect(items.page(2).next_page?).to be(false)
    end
  end

  describe '#each_page' do
    it 'requests page after page until the last one, keeping the scope' do
      stub_page({ page: '1', limit: '2', status: 'active' }, data: [{ id: 1 }, { id: 2 }], page: 1, total_pages: 3)
      stub_page({ page: '2', limit: '2', status: 'active' }, data: [{ id: 3 }, { id: 4 }], page: 2, total_pages: 3)
      stub_page({ page: '3', limit: '2', status: 'active' }, data: [{ id: 5 }], page: 3, total_pages: 3)

      ids = []
      items.where(status: 'active').per_page(2).each_page { |page| ids.concat(page.map(&:id)) }

      expect(ids).to eq([1, 2, 3, 4, 5])
    end

    it 'works when the API does not echo the page number back' do
      stub_page({ page: '1' }, data: [{ id: 1 }], total_pages: 2)
      stub_page({ page: '2' }, data: [{ id: 2 }], total_pages: 2)

      expect(items.each_page.flat_map { |page| page.map(&:id) }).to eq([1, 2])
    end

    it 'follows has_more when there is no total_pages' do
      stub_page({ page: '1' }, data: [{ id: 1 }], has_more: true)
      stub_page({ page: '2' }, data: [{ id: 2 }], has_more: false)

      expect(items.each_page.count).to eq(2)
    end

    it 'stops at max_pages' do
      stub_page({ page: '1' }, data: [{ id: 1 }], has_more: true)
      stub_page({ page: '2' }, data: [{ id: 2 }], has_more: true)

      expect(items.each_page(max_pages: 2).count).to eq(2)
      expect(WebMock).not_to have_requested(:get, 'https://api.example.com/items').with(query: { page: '3' })
    end

    it 'starts from the given page' do
      stub_page({ page: '4' }, data: [{ id: 9 }], page: 4, total_pages: 4)

      expect(items.each_page(start: 4).flat_map { |page| page.map(&:id) }).to eq([9])
    end
  end
end
