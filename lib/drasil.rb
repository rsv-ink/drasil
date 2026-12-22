# frozen_string_literal: true

require_relative 'drasil/version'

require 'spyke'
require 'json'

# Core errors
require 'drasil/error'

# Configuration and parsing
require 'drasil/config'
require 'drasil/parser'
require 'drasil/url_pattern'
require 'drasil/parser_registry'

# Middleware
require 'drasil/response/raise_error'
require 'drasil/json_parser'

# Requests
require 'drasil/request_headers'
require 'drasil/result'

# Client-based architecture
require 'drasil/client'

# Rails integration
require 'drasil/railtie' if defined?(Rails)

module Drasil
  class << self
    # Global configuration (DEPRECATED - use Drasil::Client.new instead)
    #
    # This method is maintained for backward compatibility but will be
    # removed in version 3.0.0. Please migrate to the client-based approach.
    #
    # @deprecated Use {Drasil::Client.new} instead
    #
    # @example Old way (deprecated)
    #   Drasil.configure do |config|
    #     config.base_url = "https://api.example.com"
    #   end
    #
    # @example New way (recommended)
    #   CLIENT = Drasil::Client.new(
    #     base_url: "https://api.example.com",
    #     headers: { "Authorization" => "Bearer token" },
    #     default_parser: DefaultParser
    #   )
    #
    #   class ApplicationResource < Drasil::Base
    #     self.drasil_client = CLIENT
    #   end
    #
    # @yieldparam config [Drasil::Config] The global configuration object
    def configure
      warn_deprecation

      yield(Config)

      raise Error.new('No parsers have been registered.') if Config.parsers.blank?

      # Como na v1.x, a flag global não muda o corpo das requisições.
      if Config.include_root_in_json
        warn '[Drasil] config.include_root_in_json has no effect; ' \
             'declare `include_root_in_json true` in the resource class instead.'
      end

      connection_options = {
        url: Config.base_url
      }
      connection_options[:ssl] = Config.ssl_options if Config.ssl_options
      connection_options[:proxy] = Config.proxy_options if Config.proxy_options

      request_options = { timeout: Config.timeout, open_timeout: Config.open_timeout }.compact
      connection_options[:request] = request_options unless request_options.empty?

      Spyke::Base.connection = Faraday.new(connection_options) do |conn|
        conn.headers = (Config.headers || {}).to_h.dup

        conn.request   :multipart
        conn.request   :json

        conn.adapter   Faraday.default_adapter

        conn.use JSONParser
        conn.use Drasil::Response::RaiseError

        Config.middlewares.each do |middleware|
          conn.use middleware
        end
      end
    end

    private

    def warn_deprecation
      @deprecation_warned ||= false
      return if @deprecation_warned

      warn <<~WARNING

        [DEPRECATION] Drasil.configure is deprecated and will be removed in version 3.0.0.

        Please migrate to the client-based approach:

          # Before (deprecated):
          Drasil.configure do |config|
            config.base_url = "https://api.example.com"
            config.headers = { "Authorization" => "Bearer token" }
          end

          # After (recommended):
          CLIENT = Drasil::Client.new(
            base_url: "https://api.example.com",
            headers: { "Authorization" => "Bearer token" },
            default_parser: DefaultParser
          )

          class ApplicationResource < Drasil::Base
            self.drasil_client = CLIENT
          end

          # Model.find, Model.where etc. stay exactly as they are.

        See migration guide: https://github.com/rsv-ink/drasil/blob/main/README.md#guia-de-migração

      WARNING

      @deprecation_warned = true
    end
  end
end

require 'drasil/base'
require 'drasil/relation_extensions'
