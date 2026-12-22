# frozen_string_literal: true

class ErrParser < Drasil::Parser
  def parse
    [@response, {}]
  end
end

class ErrUser < Drasil::Base
  uri 'users/(:id)'
  attributes :id, :name
end

RSpec.describe 'Errors raised to the caller', type: :integration do
  let(:client) do
    client = Drasil::Client.new(base_url: 'https://api.example.com') { |config| config.add_parser('/**', ErrParser) }
    client.register_resource(:users, ErrUser)
    client
  end

  describe 'connectivity' do
    it 'raises Drasil::TimeoutError when the response does not arrive in time' do
      stub_request(:get, 'https://api.example.com/users/1').to_raise(Faraday::TimeoutError)

      expect { client.users.find(1) }.to raise_error(Drasil::TimeoutError) { |error|
        expect(error).to be_a(Faraday::TimeoutError)
        expect(error).to be_a(Drasil::Failure)
        expect(error.status).to be_nil
      }
    end

    it 'raises Drasil::ConnectionFailed when the connection cannot be established' do
      stub_request(:get, 'https://api.example.com/users/1').to_raise(Faraday::ConnectionFailed.new('refused'))

      expect { client.users.find(1) }.to raise_error(Drasil::ConnectionFailed, /refused/)
    end

    it 'raises Drasil::SSLError when the handshake fails' do
      stub_request(:get, 'https://api.example.com/users/1').to_raise(Faraday::SSLError.new('bad cert'))

      expect { client.users.find(1) }.to raise_error(Drasil::SSLError)
    end

    it 'raises Drasil::ConnectionFailed when the connection does not open in time' do
      stub_request(:get, 'https://api.example.com/users/1').to_timeout

      expect { client.users.find(1) }.to raise_error(Drasil::ConnectionFailed) { |error|
        expect(error).not_to be_a(Spyke::ConnectionError)
      }
    end

    it "still honours Spyke's with_fallback" do
      stub_request(:get, 'https://api.example.com/users').to_timeout

      expect(client.users.with_fallback.to_a).to eq([])
      expect(client.users.with_fallback([:offline]).to_a).to eq([:offline])
    end
  end

  describe 'HTTP errors' do
    it 'exposes status and parsed body' do
      stub_request(:post, 'https://api.example.com/users')
        .to_return(status: 402, body: '{"error":{"category":"expired_card_error"}}')

      expect { client.users.create(name: 'a') }.to raise_error(Drasil::PaymentRequiredError) { |error|
        expect(error).to be_a(Drasil::ClientError)
        expect(error.status).to eq(402)
        expect(error.body).to eq(error: { category: 'expired_card_error' })
        expect(error.raw_body).to eq('{"error":{"category":"expired_card_error"}}')
      }
    end

    it 'returns the raw body when it is not JSON, and nil when it is empty' do
      stub_request(:get, 'https://api.example.com/users/1').to_return(status: 502, body: '<html>Bad Gateway</html>')
      stub_request(:get, 'https://api.example.com/users/2').to_return(status: 500, body: '')

      expect { client.users.find(1) }.to raise_error(Drasil::ServerError) { |e| expect(e.body).to eq('<html>Bad Gateway</html>') }
      expect { client.users.find(2) }.to raise_error(Drasil::ServerError) { |e| expect(e.body).to be_nil }
    end

    it 'raises Drasil::TooManyRequestsError on 429, still a ClientError' do
      stub_request(:get, 'https://api.example.com/users/1').to_return(status: 429, body: '{}')

      expect { client.users.find(1) }.to raise_error(Drasil::TooManyRequestsError) { |e| expect(e).to be_a(Drasil::ClientError) }
    end

    it 'keeps a status without a dedicated class reachable through #status' do
      stub_request(:get, 'https://api.example.com/users/1').to_return(status: 513, body: '{}')

      expect { client.users.find(1) }.to raise_error(Drasil::ServerError) { |e| expect(e.status).to eq(513) }
    end
  end

  describe 'find without a record' do
    it 'raises Drasil::RecordNotFound for a blank id, without a request' do
      expect { client.users.find(nil) }.to raise_error(Drasil::RecordNotFound, /ErrUser without an id/)
      expect(WebMock).not_to have_requested(:any, /api\.example\.com/)
    end

    it 'raises Drasil::RecordNotFound when the API answers with no data' do
      stub_request(:get, 'https://api.example.com/users/1').to_return(status: 204, body: '')

      expect { client.users.find(1) }.to raise_error(Drasil::RecordNotFound, /id=1/)
    end

    it 'is still a Spyke::ResourceNotFound, so existing rescues keep working' do
      expect { client.users.find(nil) }.to raise_error(Spyke::ResourceNotFound)
    end

    it 'is a different error from an HTTP 404' do
      stub_request(:get, 'https://api.example.com/users/1').to_return(status: 404, body: '{}')

      expect { client.users.find(1) }.to raise_error(Drasil::ResourceNotFound) { |e| expect(e.status).to eq(404) }
    end
  end

  describe 'Drasil::Failure' do
    it 'tags HTTP errors and library errors alike' do
      expect(Drasil::BadRequestError.ancestors).to include(Drasil::Failure)
      expect(Drasil::ParserNotFoundError.ancestors).to include(Drasil::Failure, Drasil::Error)
      expect(Drasil::ResourceNotRegisteredError.ancestors).to include(Drasil::Failure, Drasil::Error)
      expect(Drasil::ConfigurationError.ancestors).to include(Drasil::Failure)
      expect(Drasil::RecordNotFound.ancestors).to include(Drasil::Failure)
    end
  end
end
