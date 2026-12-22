# frozen_string_literal: true

module Drasil
  # Configuração global da v1.x, usada por `Drasil.configure`.
  #
  # @deprecated Use Drasil::Client. Será removida na 3.0.0.
  class Config
    CONFIG_KEYS = %i[
      base_url
      headers
      include_root_in_json
      page_query_name
      per_page_query_name
      ssl_options
      proxy_options
      timeout
      open_timeout
    ].freeze

    class << self
      attr_accessor(*CONFIG_KEYS)

      def parsers
        registry.to_h
      end

      def add_parser(path, parser)
        registry.add(path, parser)
      end

      def add_middleware(middleware)
        middlewares << middleware
      end

      def middlewares
        @middlewares ||= []
      end

      def reset!
        CONFIG_KEYS.each { |key| public_send("#{key}=", nil) }
        @registry = nil
        @middlewares = []
      end

      def parse(url, response)
        registry.parse(url, response)
      end

      private

      def registry
        @registry ||= ParserRegistry.new
      end
    end
  end
end
