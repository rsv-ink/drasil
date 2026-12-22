# frozen_string_literal: true

class DirectParser < Drasil::Parser
  def parse
    [@response, {}]
  end
end

DIRECT_V1 = Drasil::Client.new(base_url: 'https://direct.example.com/v1', include_root_in_json: true) do |config|
  config.add_parser('/**', DirectParser)
end

DIRECT_V2 = Drasil::Client.new(base_url: 'https://direct.example.com/v2') do |config|
  config.add_parser('/**', DirectParser)
end

class DirectBase < Drasil::Base
  self.drasil_client = DIRECT_V1
end

class DirectSeller < DirectBase
  uri 'sellers/(:id)'
  attributes :id, :name

  # Sibling resources are referenced by constant, as v1.x code does
  def documents
    DirectDocument.where(seller_id: id).to_a
  end
end

class DirectDocument < DirectBase
  self.drasil_client = DIRECT_V2
  uri 'documents/(:id)'
end

# The migration path that keeps every `Model.find` call site: bind the named
# classes to a client instead of going through register_resource.
RSpec.describe 'Binding named classes directly to a client', type: :integration do
  before do
    stub_request(:get, 'https://direct.example.com/v1/sellers/1').to_return(status: 200, body: '{"id":1}')
    stub_request(:get, %r{direct\.example\.com/v2/documents}).to_return(status: 200, body: '[]')
  end

  it 'routes each class through its own client' do
    DirectSeller.find(1).documents

    expect(WebMock).to have_requested(:get, 'https://direct.example.com/v1/sellers/1')
    expect(WebMock).to have_requested(:get, 'https://direct.example.com/v2/documents').with(query: { seller_id: '1' })
  end

  it 'keeps the classes named' do
    expect(DirectSeller.name).to eq('DirectSeller')
  end

  it 'registers the class itself when it is already bound to the client' do
    expect(DIRECT_V1.register_resource(:direct_sellers, DirectSeller)).to equal(DirectSeller)
  end

  it "applies the client's include_root_in_json" do
    expect(DirectSeller.new(name: 'a').to_params).to eq('direct_seller' => { 'name' => 'a' })
    expect(DirectDocument.new(name: 'a').to_params).to eq('name' => 'a')
  end
end
