# frozen_string_literal: true

class ReqParser < Drasil::Parser
  def parse
    return [nil, { message: @response[:message] }] if @response.is_a?(Hash) && @response.key?(:message)

    [@response, {}]
  end
end

class ReqUser < Drasil::Base
  uri 'users/(:id)'
  attributes :id, :name

  def self.suspend(id)
    request(:post, "users/#{id}/suspend")
  end
end

RSpec.describe 'Request options', type: :integration do
  def build(base_url = 'https://api.example.com', **options)
    client = Drasil::Client.new(base_url: base_url, **options) { |config| config.add_parser('/**', ReqParser) }
    client.register_resource(:users, ReqUser)
    client
  end

  let(:client) { build(headers: { 'Authorization' => 'Bearer t' }, name: :payments) }

  describe 'timeouts' do
    it 'applies timeout and open_timeout to the connection' do
      client = build(timeout: 20, open_timeout: 5)

      expect(client.connection.options.timeout).to eq(20)
      expect(client.connection.options.open_timeout).to eq(5)
    end

    it 'leaves the adapter defaults when not informed' do
      expect(client.connection.options.timeout).to be_nil
    end
  end

  describe '#with_headers' do
    before { stub_request(:any, /example\.com/).to_return(status: 200, body: '{"id":1}') }

    it 'sends the headers only inside the block, on top of the defaults' do
      client.with_headers('Idempotency-Key' => 'abc') { client.users.create(name: 'a') }
      client.users.create(name: 'b')

      expect(WebMock).to have_requested(:post, 'https://api.example.com/users')
        .with(headers: { 'Idempotency-Key' => 'abc', 'Authorization' => 'Bearer t' }).once
      expect(WebMock).to(have_requested(:post, 'https://api.example.com/users')
        .with { |request| request.headers['Idempotency-Key'].nil? }.once)
    end

    it 'merges nested blocks and restores the outer one' do
      client.with_headers('X-A' => '1') do
        client.with_headers('X-B' => '2') { client.users.find(1) }
        client.users.find(2)
      end

      expect(WebMock).to have_requested(:get, 'https://api.example.com/users/1').with(headers: { 'X-A' => '1', 'X-B' => '2' })
      expect(WebMock).to(have_requested(:get, 'https://api.example.com/users/2')
        .with { |request| request.headers['X-A'] == '1' && request.headers['X-B'].nil? })
    end

    it 'does not leak into another client' do
      other = build('https://other.example.com')

      client.with_headers('X-Tenant' => 'a') { other.users.find(1) }

      expect(WebMock).to(have_requested(:get, 'https://other.example.com/users/1')
        .with { |request| request.headers['X-Tenant'].nil? })
    end

    it 'does not leak into another thread' do
      client.with_headers('X-Tenant' => 'a') do
        Thread.new { client.users.find(1) }.join
      end

      expect(WebMock).to(have_requested(:get, 'https://api.example.com/users/1')
        .with { |request| request.headers['X-Tenant'].nil? })
    end

    it 'restores the headers when the block raises' do
      expect { client.with_headers('X-A' => '1') { raise 'boom' } }.to raise_error('boom')

      expect(Drasil::RequestHeaders.for(client.connection)).to be_nil
    end

    it 'is available on the resource class too' do
      client.users.with_headers('X-A' => '1') { client.users.find(1) }

      expect(WebMock).to have_requested(:get, 'https://api.example.com/users/1').with(headers: { 'X-A' => '1' })
    end
  end

  describe 'Drasil::Base.request' do
    it 'returns a result with status, headers, data and metadata' do
      stub_request(:post, 'https://api.example.com/users/1/suspend')
        .to_return(status: 202, body: '{"message":"already suspended"}', headers: { 'X-Request-Id' => 'r1' })

      result = client.users.suspend(1)

      expect(result).to be_a(Drasil::Result)
      expect(result.status).to eq(202)
      expect(result).to be_success
      expect(result.headers['X-Request-Id']).to eq('r1')
      expect(result.data).to be_nil
      expect(result.metadata[:message]).to eq('already suspended')
    end
  end

  describe 'instrumentation' do
    def capture
      events = []
      subscriber = ActiveSupport::Notifications.subscribe('request.drasil') { |event| events << event }
      yield
      events
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    it 'publishes request.drasil with client, resource, method, url and status' do
      stub_request(:get, 'https://api.example.com/users/1').to_return(status: 200, body: '{"id":1}')

      event = capture { client.users.find(1) }.first

      expect(event.payload).to include(method: :get, status: 200, client: :payments, resource: 'ReqUser', path: 'users/1')
      expect(event.payload[:url].to_s).to eq('https://api.example.com/users/1')
      expect(event.duration).to be >= 0
    end

    it 'reports the status and the exception when the request fails' do
      stub_request(:get, 'https://api.example.com/users/1').to_return(status: 500, body: '{}')

      events = capture { client.users.find(1) rescue nil } # rubocop:disable Style/RescueModifier

      expect(events.first.payload).to include(status: 500)
      expect(events.first.payload[:exception].first).to eq('Drasil::ServerError')
    end

    it 'still publishes request.spyke' do
      stub_request(:get, 'https://api.example.com/users/1').to_return(status: 200, body: '{"id":1}')
      seen = []
      subscriber = ActiveSupport::Notifications.subscribe('request.spyke') { |*args| seen << args.last }

      client.users.find(1)

      expect(seen.first).to include(method: :get, status: 200)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
  end
end
