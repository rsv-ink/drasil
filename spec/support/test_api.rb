# frozen_string_literal: true

# Uma integração de exemplo, montada como a documentação recomenda: um cliente,
# uma classe-base ligada a ele e os resources.
module TestApi
  BASE_URL = 'https://api.example.com/v1'

  # Envelope { data: ..., <metadados> }; qualquer outro corpo vira o próprio dado.
  class EnvelopeParser < Drasil::Parser
    def parse
      return [@response, {}] unless @response.is_a?(Hash) && @response.key?(:data)

      [@response[:data], @response.except(:data)]
    end
  end

  CLIENT = Drasil::Client.new(
    name: :test_api,
    base_url: BASE_URL,
    headers: { 'Authorization' => 'Bearer client-token' },
    default_parser: EnvelopeParser
  )

  class Base < Drasil::Base
    self.drasil_client = CLIENT
  end

  class Post < Base
    uri 'posts/(:id)'
  end

  class User < Base
    uri 'users/(:id)'
    has_many :posts, class_name: 'TestApi::Post', uri: 'users/:user_id/posts/(:id)'
    has_one :profile, class_name: 'TestApi::Post'
    scope :active, -> { where(active: true) }
  end

  class Account < Base
    uri 'accounts/(:id)'
    include_root_in_json :account
  end
end

module ApiStubs
  # json(data: {...}) ou json([..]) ou json({ ... }, status: 201)
  def json(body = nil, status: 200, **fields)
    body ||= fields
    { status: status, body: body.is_a?(String) ? body : body.to_json }
  end

  def api(path = '')
    "#{TestApi::BASE_URL}#{path}"
  end
end

RSpec.configure { |config| config.include ApiStubs }
