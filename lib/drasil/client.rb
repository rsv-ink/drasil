# frozen_string_literal: true

module Drasil
  # Main client class for creating isolated API client instances
  #
  # The Client class provides a client-based architecture that allows
  # multiple independent API clients to coexist with isolated configurations,
  # connections, and resource registries.
  #
  # @example Basic usage
  #   client = Drasil::Client.new(
  #     base_url: "https://api.example.com",
  #     headers: { "Authorization" => "Bearer token" }
  #   )
  #
  # @example Registering resources
  #   client.register_resource(:sellers, Seller, parser: SellerParser, parser_path: "/sellers/*")
  #   client.register_resource(:buyers, Buyer, parser: BuyerParser, parser_path: "/buyers/*")
  #
  # @example Accessing resources
  #   seller = client.sellers.find("123")
  #   buyers = client.buyers.where(status: "active")
  #
  # @example Multiple clients
  #  client_v1 = Drasil::Client.new(base_url: "https://api.example.com/v1")
  #  client_v2 = Drasil::Client.new(base_url: "https://api.example.com/v2")
  #
  # @example Declaring resources on a subclass
  #   class PaymentsClient < Drasil::Client
  #     resource :sellers, "Seller", parser: "SellerParser", parser_path: "/sellers/*"
  #     parser "/buyers/*", "BuyerParser"
  #   end
  #
  #   PaymentsClient.new(base_url: "https://api.example.com").sellers.find("123")
  class Client
    attr_reader :config, :connection, :name

    class << self
      # Declares a resource every instance of this client class registers
      #
      # Classes can be given as constants or as names; names are resolved when
      # the client is instantiated, which plays well with autoloading.
      #
      # @param name [Symbol] The name to register the resource under
      # @param resource_class [Class, String] The resource class or its name
      # @param parser [Class, String, nil] Parser class or its name
      # @param parser_path [String, nil] URL pattern for the parser
      def resource(name, resource_class, parser: nil, parser_path: nil)
        own_declarations << [:register_resource, [name, resource_class], { parser: parser, parser_path: parser_path }]
      end

      # Declares a parser every instance of this client class registers
      #
      # @param path [String] URL pattern
      # @param parser_class [Class, String] Parser class or its name
      def parser(path, parser_class)
        own_declarations << [:add_parser, [path, parser_class], {}]
      end

      # @return [Array] Declarations of this class and its ancestors, oldest first
      def declarations
        inherited = superclass.respond_to?(:declarations) ? superclass.declarations : []
        inherited + own_declarations
      end

      private

      def own_declarations
        @own_declarations ||= []
      end
    end

    # Creates a new Drasil client instance
    #
    # @param base_url [String] The base URL for the API
    # @param headers [Hash] Default headers to send with requests
    # @param ssl_options [Hash] SSL configuration options
    # @param proxy_options [Hash] Proxy configuration options
    # @param timeout [Numeric, nil] Seconds to wait for the whole request. Without it
    #   the adapter default applies (60s for Net::HTTP), which is rarely what you want
    # @param open_timeout [Numeric, nil] Seconds to wait for the connection to open
    # @param name [Symbol, String, nil] Identifies this client in the `request.drasil`
    #   instrumentation event
    # @param options [Hash] Additional configuration options (passed to Configuration)
    # @yield [config] Optional block to configure the client before building connection
    # @yieldparam config [Configuration] The configuration object
    #
    # @example Basic usage
    #   client = Drasil::Client.new(base_url: "https://api.example.com")
    #
    # @example With block configuration
    #   client = Drasil::Client.new(base_url: "https://api.example.com") do |config|
    #     config.add_middleware(CustomMiddleware)
    #     config.add_parser("/sellers/*", SellerParser)
    #   end
    #
    # @example With SSL
    #   client = Drasil::Client.new(
    #     base_url: "https://api.example.com",
    #     ssl_options: {
    #       verify: true,
    #       client_cert: OpenSSL::X509::Certificate.new(cert_pem),
    #       client_key: OpenSSL::PKey::RSA.new(key_pem)
    #     }
    #   )
    #
    # @example With proxy
    #   client = Drasil::Client.new(
    #     base_url: "https://api.example.com",
    #     proxy_options: { uri: "http://proxy.com:8080" }
    #   )
    def initialize(
      base_url:,
      headers: {},
      ssl_options: nil,
      proxy_options: nil,
      timeout: nil,
      open_timeout: nil,
      name: nil,
      **options,
      &block
    )
      raise ArgumentError, 'base_url cannot be blank' if base_url.blank?

      @name = name

      # Create instance context (must be created before connection)
      # Note: We pass self to context, but context is created before connection.
      # This is safe because context only stores the reference for later use.
      @config = Client::Context.new(
        client: self,
        base_url: base_url,
        headers: headers,
        ssl_options: ssl_options,
        proxy_options: proxy_options,
        timeout: timeout,
        open_timeout: open_timeout,
        **options
      )

      apply_class_declarations

      # Yield configuration for customization before building connection
      yield(@config) if block_given?

      # Build Faraday connection (after configuration is complete)
      @connection = build_connection
      @config.connection_built!
    end

    # Sends extra headers with every request this client makes inside the block
    #
    # Scoped to this client and to the current thread.
    #
    # @param headers [Hash] Headers merged over the client's default headers
    # @return [Object] The block's return value
    #
    # @example
    #   client.with_headers("Idempotency-Key" => key) do
    #     client.sellers.create(name: "Ana")
    #   end
    def with_headers(headers, &block)
      RequestHeaders.with(@connection, headers, &block)
    end

    # Registers a resource with this client
    #
    # @param name [Symbol] The name to register the resource under
    # @param resource_class [Class] The resource class (should inherit from Drasil::Base)
    # @param parser [Class, nil] Optional parser class to register
    # @param parser_path [String, nil] Optional URL pattern for the parser
    # @return [Class] The scoped resource class
    #
    # @example
    #   client.register_resource(:sellers, Seller, parser: SellerParser, parser_path: "/sellers/*")
    def register_resource(name, resource_class, parser: nil, parser_path: nil)
      @config.register_resource(name, resource_class, parser: parser, parser_path: parser_path)
    end

    # Provides dynamic access to registered resources
    #
    # @example
    #   client.sellers.find("123")
    #   client.buyers.where(status: "active")
    #
    # @raise [ArgumentError] if arguments are passed - a resource reader takes none
    def method_missing(method_name, *args, &block)
      return super unless @config.resource_registered?(method_name)

      unless args.empty? && block.nil?
        raise ArgumentError,
              "##{method_name} is a resource reader and takes no arguments; " \
              "did you mean #{method_name}.find(#{args.first.inspect})?"
      end

      @config.get_resource(method_name)
    end

    # Checks if the client responds to a method
    #
    # @param method_name [Symbol] The method name to check
    # @param include_private [Boolean] Whether to include private methods
    # @return [Boolean]
    def respond_to_missing?(method_name, include_private = false)
      @config.resource_registered?(method_name) || super
    end

    private

    # Registers what the class declared with `resource` and `parser`
    def apply_class_declarations
      self.class.declarations.each do |method_name, args, options|
        args = args.map { |arg| resolve_declared_class(arg) }
        options = options.transform_values { |value| resolve_declared_class(value) }.compact

        if method_name == :register_resource
          @config.register_resource(*args, **options)
        else
          @config.add_parser(*args)
        end
      end
    end

    # Declared classes may be given by name; paths and resource names are left alone
    def resolve_declared_class(value)
      value.is_a?(String) && value.match?(/\A(::)?[A-Z]/) ? value.constantize : value
    end

    # Builds the Faraday connection for this client
    #
    # @return [Faraday::Connection]
    def build_connection
      connection_options = {
        url: @config.base_url
      }
      connection_options[:ssl] = @config.ssl_options if @config.ssl_options
      connection_options[:proxy] = @config.proxy_options if @config.proxy_options

      request_options = { timeout: @config.timeout, open_timeout: @config.open_timeout }.compact
      connection_options[:request] = request_options unless request_options.empty?

      Faraday.new(connection_options) do |conn|
        conn.headers = @config.headers

        conn.request :multipart
        conn.request :json

        conn.adapter Faraday.default_adapter

        # Use client-aware JSON parser
        conn.use JSONParser, client: self
        conn.use Drasil::Response::RaiseError

        # Add custom middlewares
        @config.middlewares.each do |middleware|
          if middleware.is_a?(Array)
            conn.use(*middleware)
          else
            conn.use middleware
          end
        end
      end
    end
  end
end
