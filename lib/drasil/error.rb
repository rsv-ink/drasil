# frozen_string_literal: true

module Drasil
  # Tags every exception raised by Drasil.
  #
  # HTTP errors must keep inheriting from their Faraday counterparts (so existing
  # `rescue Faraday::ClientError` keeps working), which rules out a single base
  # class. This module is the common denominator instead:
  #
  # @example Rescue anything Drasil raises
  #   begin
  #     client.sellers.find("123")
  #   rescue Drasil::Failure => e
  #     logger.error(e.message)
  #   end
  module Failure
  end

  # Base class for errors that do not come from an HTTP response
  class Error < StandardError
    include Failure
  end

  # Raised when a client is configured in a way that cannot work, e.g. changing
  # connection settings after the connection was built.
  class ConfigurationError < Error
  end

  # Raised by `find` when there is nothing to build a record from: the id is
  # blank, or the API answered successfully with no data.
  #
  # Inherits from Spyke::ResourceNotFound, which is what Spyke raises in both
  # cases, so existing `rescue Spyke::ResourceNotFound` keeps working. An HTTP 404
  # is a different error: {Drasil::ResourceNotFound}.
  class RecordNotFound < Spyke::ResourceNotFound
    include Failure
  end

  # Uniform access to the HTTP response carried by an error
  #
  # @example
  #   rescue Drasil::ClientError => e
  #     e.status #=> 402
  #     e.body   #=> { error: { category: "expired_card_error" } }
  module ResponseDetails
    # @return [Integer, nil] The HTTP status, or nil when there was no response
    def status
      response_status
    end

    # @return [String, nil] The response body exactly as received
    def raw_body
      response_body
    end

    # The response body parsed as JSON with symbolized keys
    #
    # @return [Hash, Array, String, nil] The parsed body, the raw string when it
    #   is not valid JSON, or nil when the body is empty
    def body
      return @parsed_body if defined?(@parsed_body)

      @parsed_body = parse_body(response_body)
    end

    private

    def parse_body(raw)
      return raw unless raw.is_a?(String)
      return nil if raw.strip.empty?

      MultiJson.load(raw, symbolize_keys: true)
    rescue MultiJson::ParseError
      raw
    end
  end

  # Raised by Faraday::Response::RaiseError in case of a 400 response.
  class BadRequestError < Faraday::BadRequestError
  end

  # Raised by Faraday::Response::RaiseError in case of a 401 response.
  class UnauthorizedError < Faraday::UnauthorizedError
  end

  # Raised by Faraday::Response::RaiseError in case of a 403 response.
  class ForbiddenError < Faraday::ForbiddenError
  end

  # Raised by Faraday::Response::RaiseError in case of a 404 response.
  class ResourceNotFound < Faraday::ResourceNotFound
  end

  # Raised by Faraday::Response::RaiseError in case of a 407 response.
  class ProxyAuthError < Faraday::ProxyAuthError
  end

  # Raised by Faraday::Response::RaiseError in case of a 408 response.
  class RequestTimeoutError < Faraday::RequestTimeoutError
  end

  # Raised by Faraday::Response::RaiseError in case of a 409 response.
  class ConflictError < Faraday::ConflictError
  end

  # Raised by Faraday::Response::RaiseError in case of a 422 response.
  class UnprocessableEntityError < Faraday::UnprocessableEntityError
  end

  # Raised by Faraday::Response::RaiseError in case of a 4xx response not explicitly handled.
  class ClientError < Faraday::ClientError
  end

  # Raised in case of a 402 response.
  #
  # Subclass of {ClientError}, which is what a 402 raised before this class
  # existed, so `rescue Drasil::ClientError` keeps catching it.
  class PaymentRequiredError < ClientError
  end

  # Raised in case of a 429 response. Subclass of {ClientError} for the same
  # reason as {PaymentRequiredError}.
  class TooManyRequestsError < ClientError
  end

  # Raised by Faraday::Response::RaiseError in case of a 5xx response.
  class ServerError < Faraday::ServerError
  end

  # Raised when the request times out before a response arrives.
  class TimeoutError < Faraday::TimeoutError
  end

  # Raised by Faraday::Response::RaiseError in case of a nil status in response.
  class NilStatusError < Faraday::NilStatusError
  end

  # Raised when the connection to the server cannot be established.
  class ConnectionFailed < Faraday::ConnectionFailed
  end

  # Raised when the TLS handshake fails.
  class SSLError < Faraday::SSLError
  end

  # Raised by middlewares that parse the response, like the JSON response middleware.
  class ParsingError < Faraday::ParsingError
  end

  [
    BadRequestError, UnauthorizedError, ForbiddenError, ResourceNotFound, ProxyAuthError,
    RequestTimeoutError, ConflictError, UnprocessableEntityError, ClientError, ServerError,
    TimeoutError, NilStatusError, ConnectionFailed, SSLError, ParsingError
  ].each do |error_class|
    error_class.include(Failure)
    error_class.include(ResponseDetails)
  end
end
