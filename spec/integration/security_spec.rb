# frozen_string_literal: true

require 'stringio'

# Regressões da auditoria de segurança da 2.0.0.
RSpec.describe 'Security' do
  def nothing_sent
    expect(WebMock).not_to have_requested(:any, /.*/)
  end

  describe 'requests stay inside the client base URL' do
    %w[https://evil.example.org/x http://api.example.com/v1/x https://api.example.com:8443/x].each do |path|
      %i[post put patch delete].each do |verb|
        it "refuses #{verb.upcase} #{path}" do
          expect { TestApi::User.request(verb, path, {}) }
            .to raise_error(Drasil::Error, 'Request path must be relative to the client base URL')
          nothing_sent
        end
      end
    end

    # O que o Faraday faz com `//host` mudou entre versões (até a 2.14.1 ia
    # para o outro host). Em qualquer uma: ou é recusado, ou fica no host do
    # cliente.
    %w[//evil.example.org/x ////evil.example.org/x https://api.example.com//evil.example.org/x
       x:https://evil.example.org/x].each do |path|
      %i[get post delete].each do |verb|
        it "never lets #{verb.upcase} #{path} reach another host" do
          stub_request(:any, %r{\Ahttps://api\.example\.com/}).to_return(json(data: {}))

          begin
            TestApi::User.request(verb, path, {})
          rescue Drasil::Error
            nil
          end

          expect(a_request(:any, %r{\Ahttps?://evil})).not_to have_been_made
        end
      end
    end

    it 'keeps a GET with an absolute URL, or with one as an id, on the client host' do
      stub_request(:get, %r{\Ahttps://api\.example\.com/}).to_return(json(data: { id: 1 }))

      TestApi::User.request(:get, 'https://evil.example.org/x')
      TestApi::User.new(id: 1).posts.find('https://evil.example.org/x')

      expect(a_request(:get, 'https://api.example.com/x')).to have_been_made
      expect(a_request(:get, api('/users/1/posts/https:%2F%2Fevil.example.org%2Fx'))).to have_been_made
      expect(a_request(:any, %r{\Ahttps?://evil})).not_to have_been_made
    end

    it 'still sends relative paths, colons, absolute paths and queries with spaces' do
      stub_request(:any, %r{\Ahttps://api\.example\.com/}).to_return(json(data: {}))

      TestApi::User.request(:post, 'authors/1/policy', {})
      TestApi::User.request(:post, 'service:search', {})
      TestApi::User.request(:get, 'search', q: 'a b')
      TestApi::User.request(:get, '/abs')
      TestApi::User.request(:get, 'HTTPS://API.EXAMPLE.COM/v1/users')

      expect(a_request(:post, api('/authors/1/policy'))).to have_been_made
      expect(a_request(:post, api('/service:search'))).to have_been_made
      expect(a_request(:get, api('/search?q=a%20b'))).to have_been_made
      expect(a_request(:get, 'https://api.example.com/abs')).to have_been_made
      expect(a_request(:get, api('/users'))).to have_been_made
    end
  end

  describe 'dot segments' do
    it 'refuses them in ids, scopes and custom paths' do
      [
        -> { TestApi::User.find('..') },
        -> { TestApi::User.find('.') },
        -> { TestApi::User.request(:post, 'a/%2e%2E/b', {}) },
        -> { TestApi::User.request(:get, 'a/../b') },
        -> { TestApi::User.new(id: '..').destroy },
        -> { TestApi::User.new(id: '..').posts.to_a },
        -> { TestApi::User.request(:post, 'a/../b', {}) }
      ].each do |call|
        expect(&call).to raise_error(Drasil::Error, "Request path cannot contain '.' or '..' segments")
      end
      nothing_sent
    end

    it 'keeps ids that only contain dots' do
      stub_request(:get, api('/users/a.b')).to_return(json(data: { id: 'a.b' }))
      stub_request(:get, api('/users/...')).to_return(json(data: { id: '...' }))

      expect(TestApi::User.find('a.b').id).to eq('a.b')
      expect(TestApi::User.find('...').id).to eq('...')
    end
  end

  describe 'member operations without an id' do
    it 'never reach the collection' do
      [nil, '', ' ', false, [], [''], [nil], { a: nil }].each do |blank|
        expect { TestApi::User.destroy(blank) }
          .to raise_error(Drasil::RecordNotFound, "Couldn't DELETE TestApi::User without an id")
        expect { TestApi::User.new(id: blank).destroy }.to raise_error(Drasil::RecordNotFound)
        expect { TestApi::User.new(id: blank).put(:activate) }.to raise_error(Drasil::RecordNotFound)
        expect { TestApi::User.new(id: blank).patch(name: 'x') }.to raise_error(Drasil::RecordNotFound)
        expect { TestApi::User.new(id: 7).posts.new(id: blank).destroy }.to raise_error(Drasil::RecordNotFound)
      end
      nothing_sent
    end

    it 'never turn a find or a save into a collection request' do
      [[''], [nil], { a: nil }].each do |blank|
        expect { TestApi::User.find(blank) }
          .to raise_error(Drasil::RecordNotFound, "Couldn't find TestApi::User without an id")
        expect { TestApi::User.new(id: 7).posts.find(blank) }.to raise_error(Drasil::RecordNotFound)
        expect { TestApi::User.new(id: blank, name: 'x').save }.to raise_error(Drasil::RecordNotFound)
      end
      nothing_sent
    end

    it 'never reach the collection through a custom action path' do
      upsert = Class.new(TestApi::User) do
        method_for :create, :put
        def self.name = 'Upsert'
      end

      [nil, '', ' ', [], [''], [nil], { a: nil }].each do |blank|
        ['users/:id', 'users/(:id)', '/users/:id/activate'].each do |path|
          %i[put patch delete].each do |verb|
            expect { TestApi::User.new(id: blank).public_send(verb, path) }
              .to raise_error(Drasil::RecordNotFound, "Couldn't #{verb.upcase} TestApi::User without an id")
          end
          expect { upsert.new(id: blank).put(path) }.to raise_error(Drasil::RecordNotFound)
        end
      end
      nothing_sent
    end

    it 'keep custom action paths that have an id or do not use it' do
      stub_request(:any, %r{\Ahttps://api\.example\.com/}).to_return(json(data: {}))

      TestApi::User.new(id: 1).delete('users/:id')
      TestApi::User.new(id: 1).put('users/:id/activate')
      TestApi::User.new.delete('sessions/current')

      expect(a_request(:delete, api('/users/1'))).to have_been_made
      expect(a_request(:put, api('/users/1/activate'))).to have_been_made
      expect(a_request(:delete, api('/sessions/current'))).to have_been_made
    end

    it 'do not mistake a uri variable that only starts with the primary key for the id' do
      profile = Class.new(TestApi::Base) do
        uri 'users/:identity/profile'
        def self.name = 'Profile'
      end
      stub_request(:any, api('/users/z/profile')).to_return(json(data: { name: 'a' }))

      profile.new(identity: 'z', name: 'a').put
      profile.new(identity: 'z').delete

      expect(a_request(:put, api('/users/z/profile'))).to have_been_made
      expect(a_request(:delete, api('/users/z/profile'))).to have_been_made
    end

    it 'still create with POST, update with PUT and reach a resource that has no id in its uri' do
      singleton = Class.new(TestApi::Base) do
        uri 'profile'
        def self.name = 'Profile'
      end
      stub_request(:any, %r{\Ahttps://api\.example\.com/}).to_return(json(data: { id: 1 }))

      TestApi::User.create(name: 'Ana')
      TestApi::User.new(id: 1).update(name: 'Bia')
      TestApi::User.destroy(1)
      singleton.new.put(name: 'x')
      singleton.new.destroy

      expect(a_request(:post, api('/users'))).to have_been_made
      expect(a_request(:put, api('/users/1'))).to have_been_made
      expect(a_request(:delete, api('/users/1'))).to have_been_made
      expect(a_request(:put, api('/profile'))).to have_been_made
      expect(a_request(:delete, api('/profile'))).to have_been_made
    end
  end

  describe 'accepted verbs' do
    Drasil::Base::HTTP_METHODS.each do |verb|
      it "sends #{verb.upcase}" do
        stub_request(verb, api('/users')).to_return(status: 204)

        expect(TestApi::User.request(verb, 'users').status).to eq(204)
        expect(a_request(verb, api('/users'))).to have_been_made
      end
    end
  end

  describe 'redirects' do
    [301, 302, 303, 304, 307, 308].each do |status|
      it "does not follow a #{status} nor report it as success" do
        stub_request(:any, api('/users/1'))
          .to_return(status: status, headers: { 'Location' => 'https://evil.example.org/x' })

        expect { TestApi::User.new(id: 1).destroy }.to raise_error(Drasil::RedirectError) { |error|
          expect(error.response_status).to eq(status)
          expect(error).to be_a(Drasil::Failure).and be_a(Faraday::Error)
        }
        expect { TestApi::User.find(1) }.to raise_error(Drasil::RedirectError)
        expect(a_request(:any, %r{\Ahttps?://evil})).not_to have_been_made
      end
    end
  end

  describe 'parser routing' do
    let(:author_parser) { Class.new(Drasil::Parser) { def parse = [{ parser: 'author' }, {}] } }
    let(:default_parser) { Class.new(Drasil::Parser) { def parse = [{ parser: 'default' }, {}] } }

    it 'is not chosen by an id that equals the literal of another route' do
      client = Drasil::Client.new(base_url: 'https://r.example.com/v1/authors?x=1', default_parser: default_parser,
                                  parsers: { 'authors/:id' => author_parser })
      base = 'https://r.example.com/v1/authors'

      expect(client.find_parser("#{base}/authors/1")).to be(author_parser)
      expect(client.find_parser("#{base}/authors/1/books?page=2")).to be(author_parser)
      expect(client.find_parser("#{base}/publishers/authors/reviews")).to be(default_parser)
      expect(client.find_parser("#{base}/reviews/authors/9")).to be(default_parser)
      expect(client.find_parser("#{base}/authorsx/1")).to be(default_parser)
      expect(client.find_parser('https://r.example.com/v1/authors')).to be(default_parser)
    end
  end

  describe 'HTTP method' do
    it 'refuses anything that is not an HTTP verb' do
      expect { TestApi::User.request(:instance_eval, 'users') }.to raise_error(ArgumentError, /Unsupported HTTP method/)
      expect { TestApi::User.request(:close, 'users') }.to raise_error(ArgumentError)
    end
  end

  describe 'secrets stay out of diagnostics' do
    let(:events) { [] }

    around do |example|
      subscriber = ActiveSupport::Notifications.subscribe(/request\.(drasil|spyke)/) { |event| events << event }
      example.run
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    def leaked?(text)
      text.include?('s3cret') || text.include?('client-token') || text.include?('k3y')
    end

    it 'keeps query values out of events on success' do
      stub_request(:get, api('/users?token=s3cret')).to_return(json(data: []))
      stub_request(:get, api('/reports?token=s3cret')).to_return(json(data: {}))

      TestApi::User.where(token: 's3cret').to_a
      TestApi::User.request(:get, 'reports?token=s3cret')

      expect(events.size).to eq(4)
      expect(events.map { |event| event.payload.inspect }).to all(satisfy { |text| !leaked?(text) })
      expect(events.first.payload[:url].to_s).to eq(api('/users'))
      expect(events.select { |event| event.name == 'request.drasil' }.map { |event| event.payload[:path] })
        .to eq(%w[users reports])
    end

    [400, 401, 402, 403, 404, 408, 409, 422, 429, 418, 500].each do |status|
      it "keeps query values and request data out of the #{status} error" do
        stub_request(:post, api('/users?token=s3cret')).to_return(status: status, body: '{"error":"x"}')

        expect do
          TestApi::CLIENT.with_headers('X-Api-Key' => 'k3y') do
            TestApi::User.request(:post, 'users?token=s3cret', pin: 's3cret')
          end
        end.to raise_error(Drasil::Failure) { |error|
          expect(error.message).to eq("the server responded with status #{status} for POST #{api('/users')}")
          expect(leaked?(error.inspect)).to be(false)
          expect(leaked?(error.response.inspect)).to be(false)
          expect(error.response[:request][:headers]).to include('Authorization' => '[FILTERED]', 'X-Api-Key' => '[FILTERED]')
          expect(error.response_status).to eq(status)
          expect(error.body).to eq(error: 'x')
        }
        expect(events.map { |event| event.payload.inspect }).to all(satisfy { |text| !leaked?(text) })
      end
    end

    it 'turns too deep or badly encoded bodies into ParsingError, and keeps the raw error body' do
      deep = "#{'{"a":' * 1000}1#{'}' * 1000}"
      stub_request(:get, api('/users/1')).to_return(status: 200, body: deep)
      stub_request(:get, api('/users/2')).to_return(status: 200, body: "{\"a\xFF\":1}")
      stub_request(:get, api('/users/3')).to_return(status: 422, body: deep)

      expect { TestApi::User.find(1) }.to raise_error(Drasil::ParsingError)
      expect { TestApi::User.find(2) }.to raise_error(Drasil::ParsingError)
      expect { TestApi::User.find(3) }.to raise_error(Drasil::UnprocessableEntityError) { |e| expect(e.body).to eq(deep) }
    end

    it 'does not quote the response body in a parsing error' do
      stub_request(:get, api('/users/1')).to_return(status: 200, body: '{"pin":"s3cret"')

      expect { TestApi::User.find(1) }
        .to raise_error(Drasil::ParsingError, 'the response body is not valid JSON')
    end
  end

  describe 'with_headers' do
    it 'refuses header names and values that could add header lines' do
      expect { TestApi::CLIENT.with_headers("X-A\r\nX-B" => '1') { nil } }.to raise_error(ArgumentError, /Invalid header name/)
      expect { TestApi::CLIENT.with_headers('X-A' => "1\r\nX-B: 2") { nil } }.to raise_error(ArgumentError, /line breaks/)
      expect { TestApi::CLIENT.with_headers('' => '1') { nil } }.to raise_error(ArgumentError)
    end

    it 'replaces the client header whatever the key form, and lets the innermost block win' do
      client = Drasil::Client.new(base_url: 'https://keys.example.com', headers: { 'X-API-Key' => 'default' },
                                  default_parser: TestApi::EnvelopeParser)
      resource = Class.new(Drasil::Base) do
        self.drasil_client = client
        uri 'things/(:id)'
        def self.name = 'Thing'
      end
      sent = []
      stub_request(:get, 'https://keys.example.com/things/1')
        .with { |request| sent << request.headers.select { |name, _| name.downcase.tr('_', '-') == 'x-api-key' } }
        .to_return(json(data: { id: 1 }))

      client.with_headers(x_api_key: 'tenant') { resource.find(1) }
      client.with_headers('X-Api-Key' => 'outer') do
        client.with_headers('x-api-key' => 'middle') do
          client.with_headers('X-API-KEY' => 'inner') { resource.find(1) }
        end
      end

      expect(sent).to eq([{ 'X-Api-Key' => 'tenant' }, { 'X-Api-Key' => 'inner' }])
    end
  end

  describe 'uploads' do
    def upload(content_type)
      Faraday::Multipart::FilePart.new(StringIO.new('file-bytes'), content_type, 'doc.txt')
    end

    it 'refuses a content type with line breaks' do
      ["text/plain\r\nX-Injected: 1", "text/plain\rX: 1", "text/plain\nX: 1"].each do |content_type|
        expect { TestApi::User.request(:post, 'documents', file: upload(content_type)) }
          .to raise_error(Drasil::Error, /Upload content type/)
        expect { TestApi::User.request(:post, 'documents', doc: { files: [upload(content_type)] }) }
          .to raise_error(Drasil::Error)
      end
      nothing_sent
    end

    it 'refuses a field name with quotes or line breaks' do
      expect { TestApi::User.request(:post, 'documents', "f\"; name=\"owner" => upload('text/plain')) }
        .to raise_error(Drasil::Error)
      nothing_sent
    end

    it 'still sends an ordinary upload as multipart' do
      stub_request(:post, api('/documents')).to_return(json(data: { id: 1 }))

      TestApi::User.request(:post, 'documents', file: upload('text/plain'), kind: 'rg')

      expect(a_request(:post, api('/documents')).with { |request|
        request.headers['Content-Type'].start_with?('multipart/form-data') && request.body.include?('file-bytes')
      }).to have_been_made
    end
  end

  describe 'client binding' do
    it 'cannot be replaced by a key of the API response' do
      stub_request(:get, api('/users/1')).to_return(json(data: { id: 1, drasil_client: 'x' }))

      user = TestApi::User.find(1)

      expect(TestApi::User.drasil_client).to be(TestApi::CLIENT)
      expect(user.attributes[:drasil_client]).to eq('x')
    end

    it 'refuses a class with neither a client nor Drasil.configure' do
      resource = Class.new(Drasil::Base) do
        uri 'things/(:id)'
        def self.name = 'Thing'
      end

      expect { resource.find(1) }.to raise_error(Drasil::Error, /Thing has no Drasil client/)
    end

    it 'refuses an unnamed class, which would share its scope with every other unnamed class' do
      resource = Class.new(TestApi::Base) { uri 'things/(:id)' }

      expect { resource.find(1) }.to raise_error(Drasil::Error, /needs a name/)
      nothing_sent
    end
  end
end
