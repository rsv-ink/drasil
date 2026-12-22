# frozen_string_literal: true

RSpec.describe 'Errors' do
  {
    400 => Drasil::BadRequestError,
    401 => Drasil::UnauthorizedError,
    402 => Drasil::PaymentRequiredError,
    403 => Drasil::ForbiddenError,
    404 => Drasil::ResourceNotFound,
    407 => Drasil::ProxyAuthError,
    408 => Drasil::RequestTimeoutError,
    409 => Drasil::ConflictError,
    422 => Drasil::UnprocessableEntityError,
    429 => Drasil::TooManyRequestsError,
    418 => Drasil::ClientError,
    500 => Drasil::ServerError,
    513 => Drasil::ServerError
  }.each do |status, error_class|
    it "raises #{error_class} for HTTP #{status}" do
      stub_request(:get, api('/users/1')).to_return(json({ error: 'x' }, status: status))

      expect { TestApi::User.find(1) }.to raise_error(error_class) do |error|
        expect(error.response_status).to eq(status)
        expect(error).to be_a(Drasil::Failure)
      end
    end
  end

  it 'keeps 402 and 429 rescuable as ClientError' do
    expect(Drasil::PaymentRequiredError.ancestors).to include(Drasil::ClientError, Faraday::ClientError)
    expect(Drasil::TooManyRequestsError.ancestors).to include(Drasil::ClientError)
  end

  describe '#body' do
    def error_for(body)
      stub_request(:get, api('/users/1')).to_return(status: 402, body: body)
      TestApi::User.find(1)
    rescue Drasil::ClientError => e
      e
    end

    it 'is the JSON body with symbolized keys' do
      expect(error_for({ error: { category: 'expired_token_error' } }.to_json).body)
        .to eq(error: { category: 'expired_token_error' })
    end

    it 'is the raw string when the body is not JSON' do
      expect(error_for('<html>gateway</html>').body).to eq('<html>gateway</html>')
    end

    it 'is nil when the body is empty' do
      expect(error_for('').body).to be_nil
    end
  end

  describe 'connectivity' do
    it 'raises Drasil::TimeoutError when the response does not arrive in time' do
      stub_request(:get, api('/users/1')).to_raise(Faraday::TimeoutError)

      expect { TestApi::User.find(1) }.to raise_error(Drasil::TimeoutError) do |error|
        expect(error).to be_a(Faraday::TimeoutError).and be_a(Drasil::Failure)
      end
    end

    it 'raises Drasil::ConnectionFailed when the connection cannot be opened' do
      stub_request(:get, api('/users/1')).to_timeout

      expect { TestApi::User.find(1) }.to raise_error(Drasil::ConnectionFailed)
    end

    it 'raises Drasil::SSLError when the TLS handshake fails' do
      stub_request(:get, api('/users/1')).to_raise(Faraday::SSLError)

      expect { TestApi::User.find(1) }.to raise_error(Drasil::SSLError)
    end

    it 'still honours with_fallback' do
      stub_request(:get, api('/users')).to_raise(Faraday::TimeoutError)
      stub_request(:get, api('/users/1')).to_timeout

      expect(TestApi::User.all.with_fallback([]).to_a).to eq([])
      expect(TestApi::User.where(id: 1).with_fallback.find_one).to be_nil
    end
  end

  describe 'parsing' do
    it 'raises Drasil::ParsingError for a successful response with malformed JSON' do
      stub_request(:get, api('/users/1')).to_return(status: 200, body: '{not json')

      expect { TestApi::User.find(1) }.to raise_error(Drasil::ParsingError)
    end

    it 'raises ParserNotFoundError naming only the path, never the query string' do
      client = Drasil::Client.new(base_url: 'https://bare.example.com')
      resource = Class.new(Drasil::Base) do
        self.drasil_client = client
        uri 'things/(:id)'
        def self.name = 'Thing'
      end
      stub_request(:get, 'https://bare.example.com/things?token=s3cret').to_return(json([]))

      expect { resource.where(token: 's3cret').to_a }.to raise_error(Drasil::ParserNotFoundError) do |error|
        expect(error.message).to eq('No parser found for path: /things')
      end
    end
  end
end
