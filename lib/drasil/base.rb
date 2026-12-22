# frozen_string_literal: true

module Drasil
  # Base class for Drasil resources
  #
  # This class extends Spyke::Base with client-aware functionality,
  # allowing resources to be bound to specific client instances with
  # isolated configurations and connections.
  #
  # @example Basic resource
  #   class Seller < Drasil::Base
  #     attributes :id, :name, :email
  #   end
  #
  # @example With client binding
  #   client = Drasil::Client.new(base_url: "https://api.example.com")
  #   client.register_resource(:sellers, Seller)
  #   seller = client.sellers.find("123")
  class Base < Spyke::Base
    # Client-aware class attribute
    # When set, this resource will use the client's connection and configuration
    class_attribute :drasil_client

    # Whether this class (or an ancestor) chose its root wrapping with the
    # `include_root_in_json` DSL. An explicit choice beats the deprecated global
    # `Drasil::Config.include_root_in_json`.
    class_attribute :include_root_declared, instance_accessor: false, default: false

    # Request bodies are sent unwrapped by default, matching Drasil v1.x.
    #
    # Spyke defaults `include_root` to true; Drasil has always overridden it to
    # keep payloads flat. Opt into root wrapping per class with the Spyke DSL
    # (`include_root_in_json true`) or per client with
    # `Drasil::Client.new(include_root_in_json: true)`.
    self.include_root = false

    class << self
      # Override connection to use client's connection if available
      #
      # @return [Faraday::Connection] The connection for this resource
      def connection
        if drasil_client
          drasil_client.connection
        else
          super
        end
      end

      # Sets root wrapping for this class and its subclasses
      #
      # @param value [Boolean, String, Symbol] true wraps in the model name, a
      #   String/Symbol wraps in that key, false sends the body flat
      def include_root_in_json(value)
        self.include_root_declared = true
        super
      end

      # Finds a record by id
      #
      # @raise [Drasil::RecordNotFound] when the id is blank or the API answered
      #   with no data. Still a Spyke::ResourceNotFound, as before.
      # @raise [Drasil::ResourceNotFound] when the API answers 404
      def find(id = nil, &block)
        super
      rescue Spyke::ResourceNotFound => e
        raise if e.is_a?(Drasil::RecordNotFound)

        resource = name || superclass.name
        raise Drasil::RecordNotFound, "Couldn't find #{resource} without an id" if id.blank?

        raise Drasil::RecordNotFound, "Couldn't find #{resource} with id=#{id}: the response had no data"
      end

      # Performs a request and returns its {Drasil::Result}
      #
      # This is the entry point for custom actions. It publishes a
      # `request.drasil` ActiveSupport::Notifications event with :method, :path,
      # :url, :status, :client (the client's name) and :resource, plus the
      # :exception entries ActiveSupport adds when the request raises. Spyke's
      # own `request.spyke` event is still published.
      #
      # @param method [Symbol] :get, :post, :put, :patch or :delete
      # @param path [String, Spyke::Path] The path, relative to the base URL
      # @param params [Hash] Query params for GET, body otherwise
      # @return [Drasil::Result]
      #
      # @example
      #   result = Seller.request(:post, "sellers/#{id}/receiving_policy", data)
      #   result.status #=> 200
      #   result.data   #=> { id: "...", ... }
      def request(method, path, params = {})
        payload = {
          method: method,
          path: path.to_s,
          client: drasil_client&.name,
          resource: name || superclass.name
        }

        ActiveSupport::Notifications.instrument('request.drasil', payload) do |event|
          ActiveSupport::Notifications.instrument('request.spyke', method: method) do |spyke_event|
            response = send_request(method, path, params)

            spyke_event[:url] = event[:url] = response.env.url
            spyke_event[:status] = event[:status] = response.status

            Drasil::Result.new_from_response(response)
          end
        rescue Faraday::Error => e
          event[:status] = e.response_status
          raise
        end
      end

      # Sends extra headers with every request this class makes inside the block
      #
      # @param headers [Hash] Headers merged over the connection defaults
      # @return [Object] The block's return value
      #
      # @example
      #   Seller.with_headers("Idempotency-Key" => key) { Seller.create(attrs) }
      def with_headers(headers, &block)
        RequestHeaders.with(connection, headers, &block)
      end

      delegate :each_page, to: :all

      # Spyke keys the current scope by class name. Classes scoped to a client
      # are anonymous, so they would all share the key `nil` and a query on one
      # resource could run with the scope of another - even of another client.
      # Anonymous classes are keyed by identity instead.
      def current_scope=(scope)
        return super if name

        scopes = (Thread.current[:drasil_current_scopes] ||= {}.compare_by_identity)
        scope.nil? ? scopes.delete(self) : scopes[self] = scope
      end

      def current_scope
        return super if name

        Thread.current[:drasil_current_scopes]&.[](self)
      end

      # Adds pagination to the query
      #
      # Uses the client's configuration for page query name if available,
      # otherwise falls back to default behavior
      #
      # @param number [Integer] The page number
      # @return [Spyke::Relation]
      #
      # @example
      #   Seller.page(2).per_page(20)
      def page(number)
        page_query_name = ConfigResolver.resolve(
          drasil_client,
          :page_query_name,
          default: :page
        )

        where(Hash[page_query_name, number])
      end

      # Sets the number of records per page
      #
      # Uses the client's configuration for per_page query name if available,
      # otherwise falls back to default behavior
      #
      # @param number [Integer] The number of records per page
      # @return [Spyke::Relation]
      #
      # @example
      #   Seller.per_page(20).page(2)
      def per_page(number)
        per_page_query_name = ConfigResolver.resolve(
          drasil_client,
          :per_page_query_name,
          default: :per_page
        )

        where(Hash[per_page_query_name, number])
      end

      private

      # Same request Spyke builds, plus per-request headers and Drasil's own
      # connectivity errors.
      #
      # Spyke turns timeouts and refused connections into Spyke::ConnectionError,
      # a bare StandardError outside the Faraday hierarchy every other Drasil
      # error belongs to. Raising Drasil::TimeoutError / Drasil::ConnectionFailed
      # keeps `rescue Faraday::Error` and `rescue Drasil::Failure` meaningful.
      def send_request(method, path, params)
        active_connection = connection
        extra_headers = RequestHeaders.for(active_connection)

        active_connection.send(method) do |request|
          if method == :get
            path, params = merge_query_params(path, params)
            request.url path, params
          else
            request.url path.to_s
            request.body = params
          end

          request.headers.update(extra_headers) if extra_headers
        end
      rescue Faraday::TimeoutError => e
        raise e.is_a?(Drasil::Failure) ? e : Drasil::TimeoutError.new(e)
      rescue Faraday::SSLError => e
        raise e.is_a?(Drasil::Failure) ? e : Drasil::SSLError.new(e)
      rescue Faraday::ConnectionFailed => e
        raise e.is_a?(Drasil::Failure) ? e : Drasil::ConnectionFailed.new(e)
      end
    end

    # The root wrapping in effect for this record
    #
    # Precedence: the client's `include_root_in_json` when the class is bound to
    # a client; otherwise the class's own DSL; otherwise the deprecated global
    # `Drasil::Config.include_root_in_json`; otherwise flat (the v1.x default).
    # The global never reaches a class bound to a client.
    def include_root
      klass = self.class

      if (client = klass.drasil_client)
        preference = client.config.include_root_in_json
        return preference.nil? ? super : preference
      end

      return super if klass.include_root_declared

      preference = Config.include_root_in_json
      preference.nil? ? super : preference
    end

    def include_root?
      include_root ? true : false
    end
  end
end
