# frozen_string_literal: true

module Drasil
  # Headers that apply only to the requests made inside a block
  #
  # They are scoped to one connection and to the current thread, so two clients
  # (or two threads on the same client) never see each other's headers.
  #
  # @example
  #   client.with_headers("Idempotency-Key" => key) do
  #     client.sellers.create(name: "Ana")
  #   end
  module RequestHeaders
    STORE_KEY = :drasil_request_headers

    class << self
      # @param connection [Faraday::Connection] The connection the headers apply to
      # @param headers [Hash] Headers merged over the connection defaults
      # @yield The block whose requests carry the headers
      # @return [Object] The block's return value
      def with(connection, headers)
        store = (Thread.current[STORE_KEY] ||= {}.compare_by_identity)
        previous = store[connection]
        store[connection] = (previous || {}).merge(headers.to_h.transform_keys(&:to_s))

        yield
      ensure
        if store
          previous ? store[connection] = previous : store.delete(connection)
        end
      end

      # @param connection [Faraday::Connection]
      # @return [Hash, nil] The headers in effect for this connection, if any
      def for(connection)
        Thread.current[STORE_KEY]&.[](connection)
      end
    end
  end
end
