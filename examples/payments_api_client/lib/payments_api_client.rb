# frozen_string_literal: true

require_relative "payments_api_client/version"

require "drasil"

require "payments_api_client/parsers/default_parser"
require "payments_api_client/resources/base"
require "payments_api_client/resources/seller"

module PaymentsApiClient
  class << self
    attr_reader :client

    # Chame uma vez, no boot da aplicação. A credencial vem de fora do código:
    #
    #   PaymentsApiClient.configure(
    #     base_url: ENV.fetch("PAYMENTS_API_BASE_URL"),
    #     token: ENV.fetch("PAYMENTS_API_TOKEN")
    #   )
    def configure(base_url:, token:, **options)
      @client = Drasil::Client.new(
        name: :payments_api,
        base_url: base_url,
        headers: { "Authorization" => "Bearer #{token}" },
        open_timeout: 5,
        timeout: 20,
        per_page_query_name: :limit,
        default_parser: Parsers::DefaultParser,
        **options
      )

      Resources::Base.drasil_client = @client
    end
  end
end
