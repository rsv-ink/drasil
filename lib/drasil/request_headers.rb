# frozen_string_literal: true

module Drasil
  # Headers that apply only to the requests made inside a block
  #
  # They are scoped to one connection and to the current fiber (so also to the
  # current thread): two clients, two threads or two fibers never see each
  # other's headers. A request made after the block returns, such as a lazy
  # relation loaded later, or made from another fiber (`Enumerator#next`), is
  # sent without them.
  #
  # @example
  #   client.with_headers("Idempotency-Key" => key) do
  #     Seller.create(name: "Ana")
  #   end
  module RequestHeaders
    STORE_KEY = :drasil_request_headers
    # RFC 7230 token
    HEADER_NAME = /\A[!#$%&'*+\-.^_`|~0-9A-Za-z]+\z/

    class << self
      # @param connection [Faraday::Connection] The connection the headers apply to
      # @param headers [Hash] Headers merged over the connection defaults
      # @yield The block whose requests carry the headers
      # @return [Object] The block's return value
      # @raise [ArgumentError] when a name is not an HTTP token or a value has a
      #   line break
      def with(connection, headers)
        extra = validated(headers)
        store = (Thread.current[STORE_KEY] ||= {}.compare_by_identity)
        previous = store[connection]
        # Headers do Faraday: `x_api_key:` vira X-Api-Key e a comparação ignora
        # caixa, então o header do bloco substitui o do cliente, e o bloco mais
        # interno sempre ganha.
        store[connection] = Faraday::Utils::Headers.new(previous || {}).update(extra)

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

      private

      def validated(headers)
        headers.to_h.to_h do |name, value|
          raise ArgumentError, "Invalid header name #{name.inspect}" unless HEADER_NAME.match?(name.to_s)
          raise ArgumentError, "Header #{name} cannot contain line breaks" if value.to_s.match?(/[\r\n\0]/)

          [name, value]
        end
      end
    end
  end
end
