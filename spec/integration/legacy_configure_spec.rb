# frozen_string_literal: true

class LegacyParser < Drasil::Parser
  def parse
    [@response, {}]
  end
end

class LegacyHistoryParser < Drasil::Parser
  def parse
    [@response.merge(parsed_by: 'history'), {}]
  end
end

class LegacyWidget < Drasil::Base
  uri 'widgets/(:id)'
end

class LegacyBalance < Drasil::Base
  uri 'sellers/:seller_id/balances/(:id)'
end

RSpec.describe 'Drasil.configure (deprecated v1.x API)' do
  around do |example|
    previous = Spyke::Base.connection
    Drasil.instance_variable_set(:@deprecation_warned, true)
    example.run
  ensure
    Spyke::Base.connection = previous
  end

  def configure(**settings)
    Drasil.configure do |config|
      config.base_url = 'https://legacy.example.com'
      config.add_parser 'widgets', LegacyParser
      settings.each { |key, value| config.public_send("#{key}=", value) }
      yield config if block_given?
    end
  end

  it 'warns about the deprecation once' do
    Drasil.instance_variable_set(:@deprecation_warned, false)

    expect { configure }.to output(/Drasil.configure is deprecated/).to_stderr
    expect { configure }.not_to output.to_stderr
  end

  it 'serves unbound resources, with the global headers' do
    configure(headers: { 'Authorization' => 'legacy-token' })
    request = stub_request(:get, 'https://legacy.example.com/widgets/1')
              .with(headers: { 'Authorization' => 'legacy-token' }).to_return(json(id: 1))

    expect(LegacyWidget.find(1).id).to eq(1)
    expect(request).to have_been_requested
  end

  it 'works without headers' do
    configure
    stub_request(:get, 'https://legacy.example.com/widgets/1').to_return(json(id: 1))

    expect(LegacyWidget.find(1).id).to eq(1)
  end

  it 'requires at least one parser' do
    expect { Drasil.configure { |config| config.base_url = 'https://legacy.example.com' } }
      .to raise_error(Drasil::Error, /No parsers/)
  end

  it 'applies timeouts' do
    configure(timeout: 15, open_timeout: 3)

    expect(Spyke::Base.connection.options.timeout).to eq(15)
    expect(Spyke::Base.connection.options.open_timeout).to eq(3)
  end

  it 'uses the configured pagination names, and :page / :per_page without them' do
    configure(page_query_name: :pg, per_page_query_name: :limit)
    custom = stub_request(:get, 'https://legacy.example.com/widgets?pg=2&limit=5').to_return(json([]))
    LegacyWidget.page(2).per_page(5).to_a
    expect(custom).to have_been_requested

    Drasil::Config.reset!
    configure
    default = stub_request(:get, 'https://legacy.example.com/widgets?page=2&per_page=5').to_return(json([]))
    LegacyWidget.page(2).per_page(5).to_a
    expect(default).to have_been_requested
  end

  it 'picks the most specific parser regardless of registration order' do
    configure do |config|
      config.add_parser 'sellers/:seller_id/balances', LegacyParser
      config.add_parser 'sellers/:seller_id/balances/history', LegacyHistoryParser
    end
    stub_request(:get, 'https://legacy.example.com/sellers/1/balances/history').to_return(json(id: 1))

    expect(LegacyBalance.where(seller_id: 1).find('history').parsed_by).to eq('history')
  end

  it 'keeps the body without a root and says that the global flag has no effect' do
    expect { configure(include_root_in_json: true) }.to output(/include_root_in_json has no effect/).to_stderr
    request = stub_request(:post, 'https://legacy.example.com/widgets')
              .with(body: { name: 'x' }.to_json).to_return(json(id: 1))

    LegacyWidget.create(name: 'x')

    expect(request).to have_been_requested
  end

  it 'does not touch resources bound to a client, and is not touched by them' do
    configure(headers: { 'Authorization' => 'legacy-token' }, page_query_name: :pg)
    bound = stub_request(:get, api('/users?page=1'))
            .with(headers: { 'Authorization' => 'Bearer client-token' }).to_return(json(data: []))
    legacy = stub_request(:get, 'https://legacy.example.com/widgets?pg=1').to_return(json([]))

    TestApi::User.page(1).to_a
    LegacyWidget.page(1).to_a

    expect(bound).to have_been_requested
    expect(legacy).to have_been_requested
  end
end
