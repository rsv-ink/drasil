# frozen_string_literal: true

module Drasil
  # The outcome of a request: parsed data, metadata and the HTTP status
  #
  # Returned by `Drasil::Base.request`, which is the entry point for custom
  # actions that do not fit find/create/update/destroy. Spyke's own result only
  # carries the body, which is not enough for endpoints that answer with a bare
  # status or with a message instead of a resource.
  #
  # @example A custom action
  #   class Subscription < Drasil::Base
  #     def self.suspend(id)
  #       result = request(:post, "subscriptions/#{id}/suspend")
  #       result.data ? new_instance_from_result(result) : result.metadata[:message]
  #     end
  #   end
  class Result < Spyke::Result
    attr_reader :status, :headers

    # @param response [Faraday::Response]
    # @return [Drasil::Result]
    def self.new_from_response(response)
      new(response.body, status: response.status, headers: response.headers)
    end

    # @param body [Hash] The body produced by {Drasil::JSONParser}
    # @param status [Integer, nil] The HTTP status
    # @param headers [Hash, nil] The response headers
    def initialize(body, status: nil, headers: nil)
      super(body)
      @status = status
      @headers = headers || {}
    end

    # @return [Boolean] true for a 2xx status
    def success?
      status.to_i.between?(200, 299)
    end
  end
end
