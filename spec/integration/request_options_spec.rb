# frozen_string_literal: true

RSpec.describe 'Request options' do
  describe 'timeouts' do
    it 'configures the connection with timeout and open_timeout' do
      client = Drasil::Client.new(base_url: 'https://t.example.com', timeout: 20, open_timeout: 5)

      expect(client.connection.options.timeout).to eq(20)
      expect(client.connection.options.open_timeout).to eq(5)
    end

    it 'leaves the adapter defaults alone when nothing is given' do
      client = Drasil::Client.new(base_url: 'https://t.example.com')

      expect(client.connection.options.timeout).to be_nil
      expect(client.connection.options.open_timeout).to be_nil
    end
  end

  describe 'with_headers' do
    before { stub_request(:get, api('/users/1')).to_return(json(data: { id: 1 })) }

    def sent_with(headers)
      a_request(:get, api('/users/1')).with(headers: headers)
    end

    it 'adds headers to the requests made inside the block, on top of the client headers' do
      TestApi::CLIENT.with_headers('Idempotency-Key' => 'k1') { TestApi::User.find(1) }

      expect(sent_with('Idempotency-Key' => 'k1', 'Authorization' => 'Bearer client-token')).to have_been_made
    end

    it 'stops sending them after the block, even when it raises' do
      begin
        TestApi::CLIENT.with_headers('Idempotency-Key' => 'k1') { raise 'boom' }
      rescue RuntimeError
        nil
      end

      TestApi::User.find(1)

      expect(a_request(:get, api('/users/1')).with { |r| r.headers.key?('Idempotency-Key') }).not_to have_been_made
    end

    it 'merges nested blocks and restores the outer one' do
      TestApi::CLIENT.with_headers('X-A' => '1') do
        TestApi::CLIENT.with_headers('X-B' => '2') { TestApi::User.find(1) }
        expect(sent_with('X-A' => '1', 'X-B' => '2')).to have_been_made

        WebMock.reset_executed_requests!
        TestApi::User.find(1)
        expect(a_request(:get, api('/users/1')).with { |r| r.headers.key?('X-B') }).not_to have_been_made
      end
    end

    it 'is available on the resource class' do
      TestApi::User.with_headers('X-Request-Id' => 'r1') { TestApi::User.find(1) }

      expect(sent_with('X-Request-Id' => 'r1')).to have_been_made
    end

    it 'does not reach another client' do
      other = Drasil::Client.new(base_url: 'https://o.example.com', default_parser: TestApi::EnvelopeParser)
      resource = Class.new(Drasil::Base) do
        self.drasil_client = other
        uri 'things/(:id)'
        def self.name = 'Thing'
      end
      stub_request(:get, 'https://o.example.com/things/1').to_return(json(data: { id: 1 }))

      TestApi::CLIENT.with_headers('X-Secret' => 's') { resource.find(1) }

      expect(a_request(:get, 'https://o.example.com/things/1').with { |r| r.headers.key?('X-Secret') })
        .not_to have_been_made
    end

    it 'does not reach another thread' do
      TestApi::CLIENT.with_headers('X-Secret' => 's') do
        Thread.new { TestApi::User.find(1) }.join
      end

      expect(a_request(:get, api('/users/1')).with { |r| r.headers.key?('X-Secret') }).not_to have_been_made
    end
  end

  describe 'middlewares' do
    let(:stamp) do
      Class.new(Faraday::Middleware) do
        def initialize(app, value = 'default')
          super(app)
          @value = value
        end

        def on_request(env)
          env.request_headers['X-Stamp'] = @value
        end
      end
    end

    it 'runs middlewares given to new or added inside the block, with their arguments' do
      middleware = stamp
      client = Drasil::Client.new(base_url: 'https://m.example.com', default_parser: TestApi::EnvelopeParser) do |c|
        c.add_middleware(middleware, 'from-block')
      end
      stub_request(:get, 'https://m.example.com/ping').to_return(json(data: {}))

      client.connection.get('ping')

      expect(a_request(:get, 'https://m.example.com/ping').with(headers: { 'X-Stamp' => 'from-block' }))
        .to have_been_made
    end

    it 'refuses a middleware after the connection is built, instead of ignoring it' do
      client = Drasil::Client.new(base_url: 'https://m.example.com')

      expect { client.add_middleware(stamp) }.to raise_error(Drasil::Error, /inside the Drasil::Client.new block/)
    end
  end

  describe 'instrumentation' do
    def events
      captured = []
      subscriber = ActiveSupport::Notifications.subscribe('request.drasil') { |event| captured << event }
      yield
      captured
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    it 'publishes request.drasil with client, resource, method, path and status' do
      stub_request(:get, api('/users/1')).to_return(json(data: { id: 1 }))

      payload = events { TestApi::User.find(1) }.first.payload

      expect(payload).to include(client: :test_api, resource: 'TestApi::User', method: :get,
                                 path: 'users/1', status: 200)
    end

    it 'records the status and the exception when the request fails' do
      stub_request(:get, api('/users/1')).to_return(json({}, status: 503))

      captured = events do
        TestApi::User.find(1)
      rescue Drasil::ServerError
        nil
      end

      expect(captured.first.payload).to include(status: 503)
      expect(captured.first.payload[:exception].first).to eq('Drasil::ServerError')
    end

    it 'never puts header values in the payload' do
      stub_request(:get, api('/users/1')).to_return(json(data: { id: 1 }))

      payload = events { TestApi::CLIENT.with_headers('X-Secret' => 's3cret') { TestApi::User.find(1) } }.first.payload

      expect(payload.to_s).not_to include('client-token', 's3cret')
    end
  end
end
