# frozen_string_literal: true

module Drasil
  # Raised when a resource name is not registered in a client
  #
  # Not to be confused with {Drasil::ResourceNotFound}, which is the HTTP 404
  # returned by the remote API.
  #
  # @example
  #   client.config.get_resource(:unknown)
  #   #=> Drasil::ResourceNotRegisteredError
  class ResourceNotRegisteredError < Error
  end
end
