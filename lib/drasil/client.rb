# frozen_string_literal: true

module Drasil
  # Um cliente de API: conexão, timeouts e parsers de uma integração.
  #
  # Crie um por API e ligue a ele a classe-base dos resources:
  #
  #   PAYMENTS = Drasil::Client.new(
  #     name: :payments,
  #     base_url: "https://api.example.com/v1",
  #     headers: { "Authorization" => token },
  #     open_timeout: 5,
  #     timeout: 20,
  #     default_parser: Payments::Parsers::DefaultParser
  #   )
  #
  #   class Payments::Base < Drasil::Base
  #     self.drasil_client = PAYMENTS
  #   end
  #
  # A conexão é montada no `new` e não muda depois. Parsers podem ser
  # registrados a qualquer momento com `add_parser`.
  class Client
    attr_reader :name, :base_url, :connection, :page_query_name, :per_page_query_name

    # @param base_url [String] URL base da API
    # @param name [Symbol, nil] identifica o cliente na instrumentação
    # @param headers [Hash] headers enviados em toda requisição
    # @param ssl_options [Hash, nil] repassado ao Faraday (`ssl:`)
    # @param proxy_options [Hash, String, nil] repassado ao Faraday (`proxy:`)
    # @param timeout [Numeric, nil] segundos para cada leitura ou escrita no socket
    #   (semântica do Net::HTTP). Não é o tempo total da requisição: uma API que
    #   responde aos poucos pode passar dele.
    # @param open_timeout [Numeric, nil] segundos para abrir a conexão
    # @param default_parser [Class, nil] parser usado quando nenhum caminho casa
    # @param parsers [Hash{String => Class}] parsers por caminho
    # @param middlewares [Array] middlewares Faraday extras (classe, ou [classe, *args])
    # @yieldparam client [Drasil::Client] para `add_parser` e `add_middleware`
    def initialize(
      base_url:,
      name: nil,
      headers: {},
      ssl_options: nil,
      proxy_options: nil,
      timeout: nil,
      open_timeout: nil,
      page_query_name: :page,
      per_page_query_name: :per_page,
      default_parser: nil,
      parsers: {},
      middlewares: []
    )
      raise ArgumentError, 'base_url cannot be blank' if base_url.blank?

      ensure_no_credentials_in!(base_url.to_s)

      @name = name
      @base_url = base_url.to_s.dup.freeze
      @page_query_name = page_query_name
      @per_page_query_name = per_page_query_name
      @registry = ParserRegistry.new(base_path: UrlPattern.path_of(@base_url))
      @registry.default = default_parser
      @middlewares = middlewares.dup
      parsers.each { |path, parser_class| add_parser(path, parser_class) }

      yield self if block_given?

      @middlewares.freeze
      @connection = build_connection(
        headers: headers, ssl_options: ssl_options, proxy_options: proxy_options,
        timeout: timeout, open_timeout: open_timeout
      )
    end

    def add_parser(path, parser_class)
      @registry.add(path, parser_class)
    end

    # Só dentro do bloco do `new`: depois a conexão já está montada.
    def add_middleware(middleware, *args)
      if @middlewares.frozen?
        raise Drasil::Error, 'Middlewares must be added inside the Drasil::Client.new block: ' \
                             'the connection is already built'
      end

      @middlewares << [middleware, *args]
    end

    def default_parser
      @registry.default
    end

    def parsers
      @registry.to_h
    end

    def find_parser(url)
      @registry.find(url)
    end

    def parse(url, response)
      @registry.parse(url, response)
    end

    # Headers que valem só para as requisições feitas dentro do bloco, neste
    # cliente e nesta fiber (portanto, nesta thread). Valem para todo resource
    # do cliente. Uma relação lazy carregada depois do bloco sai sem eles:
    # carregue-a dentro do bloco (`to_a`).
    #
    #   client.with_headers("Idempotency-Key" => key) { Charge.create(...) }
    def with_headers(headers, &block)
      RequestHeaders.with(@connection, headers, &block)
    end

    # Não imprime a conexão: ela carrega os headers, e neles as credenciais.
    def inspect
      "#<#{self.class.name} name=#{@name.inspect} base_url=#{safe_base_url.inspect}>"
    end

    # Como o `inspect`: sem a conexão e sem os headers.
    def as_json(*)
      { 'name' => @name, 'base_url' => safe_base_url }
    end

    private

    # base_url sem query string nem fragmento, que podem carregar uma chave.
    def safe_base_url
      @base_url.sub(/[?#].*\z/m, '')
    end

    # `usuario:senha@` na URL seria descartado em silêncio (os headers do
    # cliente substituem o Basic que o Faraday monta) e apareceria em `base_url`.
    def ensure_no_credentials_in!(url)
      userinfo = begin
        URI.parse(url).userinfo
      rescue URI::InvalidURIError
        raise ArgumentError, 'base_url is not a valid URL'
      end
      return if userinfo.nil?

      raise ArgumentError, 'base_url cannot carry credentials (user:password@): send them in `headers`'
    end

    def build_connection(headers:, ssl_options:, proxy_options:, timeout:, open_timeout:)
      options = { url: @base_url }
      options[:ssl] = ssl_options if ssl_options
      options[:proxy] = proxy_options if proxy_options
      request_options = { timeout: timeout, open_timeout: open_timeout }.compact
      options[:request] = request_options unless request_options.empty?

      Faraday.new(options) do |conn|
        conn.headers = (headers || {}).to_h.dup
        conn.request :multipart
        conn.request :json
        conn.adapter Faraday.default_adapter
        conn.use JSONParser, client: self
        conn.use Drasil::Response::RaiseError
        @middlewares.each { |middleware| conn.use(*Array(middleware)) }
      end
    end
  end
end
