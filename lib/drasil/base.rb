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


    # Corpo sem root por padrão, como na v1.x. Quem precisa de root declara
    # `include_root_in_json true` (ou o nome do root) na classe.
    include_root_in_json false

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

      # Filtra pela página, usando o nome de parâmetro do cliente.
      def page(number)
        where(pagination_param(:page_query_name, :page) => number)
      end

      # Define o tamanho da página, usando o nome de parâmetro do cliente.
      def per_page(number)
        where(pagination_param(:per_page_query_name, :per_page) => number)
      end

      private

      def pagination_param(key, default)
        return drasil_client.public_send(key) if drasil_client

        Config.public_send(key) || default
      end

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
  end
end
