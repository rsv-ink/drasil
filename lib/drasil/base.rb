# frozen_string_literal: true

module Drasil
  # Base class for Drasil resources
  #
  # This class extends Spyke::Base with client-aware functionality,
  # allowing resources to be bound to specific client instances with
  # isolated configurations and connections.
  #
  # @example Basic resource
  #   class Author < Drasil::Base
  #     attributes :id, :name, :email
  #   end
  #
  # @example With client binding
  #   CLIENT = Drasil::Client.new(base_url: "https://api.example.com", default_parser: DefaultParser)
  #
  #   class ApplicationResource < Drasil::Base
  #     self.drasil_client = CLIENT
  #   end
  class Base < Spyke::Base
    # Client-aware class attribute
    # When set, this resource will use the client's connection and configuration.
    # Sem accessor de instância: o Spyke atribui cada chave da resposta por
    # setter, e uma chave `drasil_client` não pode alcançar a ligação.
    class_attribute :drasil_client, instance_accessor: false

    HTTP_METHODS = %i[get post put patch delete head options].freeze
    # `.` e `..`, também percent-encoded: o Faraday os resolve e a requisição
    # sairia do recurso.
    DOT_SEGMENT = /\A(?:\.|%2e){1,2}\z/i
    UNSAFE_PART_TEXT = /[\r\n\0]/

    # Corpo sem root por padrão, como na v1.x. Quem precisa de root declara
    # `include_root_in_json true` (ou o nome do root) na classe.
    include_root_in_json false

    # PUT, PATCH e DELETE num registro sem id iriam para o caminho da coleção:
    # com `users/(:id)`, `User.destroy(nil)` viraria `DELETE /users`. Um resource
    # sem a chave primária na `uri` (um singleton, como `profile`) não é afetado.
    # Numa ação com caminho em String, vale a chave primária desse caminho.
    %i[put patch delete].each do |verb|
      define_method(verb) do |action = nil, params = {}|
        ensure_member_path!(verb, action)
        super(action, params)
      end
    end

    private

    def ensure_member_path!(verb, action)
      custom_path = action.is_a?(String)
      path = custom_path ? Spyke::Path.new(action) : uri
      return unless self.class.blank_id?(id) && path&.variables&.include?(self.class.primary_key.to_sym)
      # O `save` de um registro novo pode usar PUT, mas nunca passa um caminho.
      return if !custom_path && self.class.method_for(:create) == verb

      resource = self.class.name || self.class.superclass.name
      raise Drasil::RecordNotFound, "Couldn't #{verb.to_s.upcase} #{resource} without an id"
    end

    class << self
      # Override connection to use client's connection if available
      #
      # @return [Faraday::Connection] The connection for this resource
      # @raise [Drasil::Error] when the class has no client and there is no
      #   legacy `Drasil.configure` connection, or when a client is bound to a
      #   class without a name
      def connection
        connection_of(drasil_client)
      end

      # Finds a record by id
      #
      # @raise [Drasil::RecordNotFound] when the id is blank or the API answered
      #   with no data. Still a Spyke::ResourceNotFound, as before.
      # @raise [Drasil::ResourceNotFound] when the API answers 404
      def find(id = nil, &block)
        super(blank_id?(id) ? nil : id, &block)
      rescue Spyke::ResourceNotFound => e
        raise if e.is_a?(Drasil::RecordNotFound)

        resource = name || superclass.name
        raise Drasil::RecordNotFound, "Couldn't find #{resource} without an id" if blank_id?(id)

        raise Drasil::RecordNotFound, "Couldn't find #{resource} with id=#{id}: the response had no data"
      end

      # Uma lista ou hash só com valores vazios também não identifica registro:
      # `[""]` (o `params[:id]` de `?id[]=`) some ao expandir a `uri`, e sobraria
      # o caminho da coleção.
      #
      # @api private
      def blank_id?(id)
        case id
        when Hash then id.values.all? { |value| blank_id?(value) }
        when Array then id.all? { |value| blank_id?(value) }
        else id.blank?
        end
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
      # @param path [String, Spyke::Path] The path, relative to the base URL. A
      #   path that resolves to another scheme, host or port, or that has a `.`
      #   or `..` segment, raises Drasil::Error before anything is sent. Values
      #   interpolated into it are not encoded: use
      #   `Spyke::Path.new("authors/:id/policy", id: id)` or
      #   `ERB::Util.url_encode(id)` for anything that is not a literal.
      # @param params [Hash] Query params for GET, body otherwise
      # @return [Drasil::Result]
      #
      # @example
      #   path = Spyke::Path.new("authors/:id/preferences", id: id)
      #   result = Author.request(:post, path, data)
      #   result.status #=> 200
      #   result.data   #=> { id: "...", ... }
      def request(method, path, params = {})
        # Lido uma vez: o evento nomeia o mesmo cliente que faz a requisição.
        client = drasil_client
        active_connection = connection_of(client)
        payload = {
          method: method,
          path: path.to_s.sub(/[?#].*\z/m, ''),
          client: client&.name,
          resource: name || superclass.name
        }

        ActiveSupport::Notifications.instrument('request.drasil', payload) do |event|
          ActiveSupport::Notifications.instrument('request.spyke', method: method) do |spyke_event|
            response = send_request(method, path, params, active_connection)

            # Sem query string: ela pode carregar credencial ou dado pessoal.
            spyke_event[:url] = event[:url] = Drasil::Response.url_without_query(response.env.url)
            spyke_event[:status] = event[:status] = response.status

            Drasil::Result.new_from_response(response)
          end
        rescue Faraday::Error => e
          event[:status] = e.response_status
          raise
        end
      end

      # Sends extra headers with the requests made inside the block
      #
      # The headers belong to the connection, not to this class: every resource
      # of the same client sends them while the block runs. They apply to the
      # current fiber only, and only to requests made before the block returns,
      # so load relations inside it (`to_a`) instead of returning them lazy.
      #
      # @param headers [Hash] Headers merged over the connection defaults
      # @return [Object] The block's return value
      #
      # @example
      #   Author.with_headers("Idempotency-Key" => key) { Author.create(attrs) }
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

      def connection_of(client)
        unless client
          return Spyke::Base.connection || raise(Drasil::Error, "#{name || superclass.name} has no Drasil client: set " \
                                               '`self.drasil_client = CLIENT` in the resource base class')
        end

        # O Spyke guarda o escopo corrente pelo nome da classe: classes sem nome
        # dividiriam o mesmo escopo, e com ele o cliente uma da outra.
        if name.nil?
          raise Drasil::Error, 'A resource class bound to a Drasil client needs a name: assign it to a ' \
                               'constant or define `self.name`'
        end

        client.connection
      end

      def pagination_param(key, default)
        return drasil_client.public_send(key) if drasil_client

        Config.public_send(key) || default
      end

      def send_request(method, path, params, active_connection)
        unless HTTP_METHODS.include?(method)
          raise ArgumentError, "Unsupported HTTP method #{method.inspect}: use one of #{HTTP_METHODS.inspect}"
        end

        extra_headers = RequestHeaders.for(active_connection)

        # `run_request`, e não `public_send(method)`: na conexão do Faraday,
        # `options` é o accessor de configuração, não o verbo.
        active_connection.run_request(method, nil, nil, nil) do |request|
          if method == :get
            path, params = merge_query_params(path, params)
            request.url path, params
          else
            request.url path.to_s
            ensure_safe_upload_parts!(params)
            request.body = params
          end

          # Levantar aqui é antes de qualquer envio.
          ensure_inside_base_url!(active_connection, request.path)

          request.headers.update(extra_headers) if extra_headers
        end
      rescue Faraday::TimeoutError => e
        raise e.is_a?(Drasil::Failure) ? e : Drasil::TimeoutError.new(e)
      rescue Faraday::SSLError => e
        raise e.is_a?(Drasil::Failure) ? e : Drasil::SSLError.new(e)
      rescue Faraday::ConnectionFailed => e
        raise e.is_a?(Drasil::Failure) ? e : Drasil::ConnectionFailed.new(e)
      end

      # Confere o caminho que o Faraday vai resolver, não o argumento cru: o
      # Spyke e o Faraday o reescrevem antes (`https://a//b/x` vira `//b/x`).
      def ensure_inside_base_url!(active_connection, effective_path)
        if effective_path.to_s.sub(/[?#].*\z/m, '').split('/').any? { |segment| DOT_SEGMENT.match?(segment) }
          raise Drasil::Error, "Request path cannot contain '.' or '..' segments"
        end

        base = active_connection.url_prefix
        target = active_connection.build_exclusive_url(effective_path)
        return if target.scheme == base.scheme && target.host.to_s.casecmp?(base.host.to_s) && target.port == base.port

        raise Drasil::Error, 'Request path must be relative to the client base URL'
      end

      # O content type e o nome do campo de um upload vão crus para o cabeçalho
      # da parte multipart: quebra de linha neles criaria cabeçalhos novos.
      def ensure_safe_upload_parts!(value, key = nil)
        case value
        when Hash then value.each { |name, item| ensure_safe_upload_parts!(item, name) }
        when Array then value.each { |item| ensure_safe_upload_parts!(item, key) }
        else
          return unless value.respond_to?(:content_type) && value.respond_to?(:read)

          if value.content_type.to_s.match?(UNSAFE_PART_TEXT) || key.to_s.match?(/[\r\n\0"]/)
            raise Drasil::Error, 'Upload content type and field name cannot contain line breaks or quotes'
          end
        end
      end
    end
  end
end
