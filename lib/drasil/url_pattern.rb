# frozen_string_literal: true

module Drasil
  # Padrão de caminho usado para escolher o parser de uma resposta.
  #
  # Um padrão é uma sequência de segmentos: literais (`sellers`) ou parâmetros
  # (`:id`, que vale por exatamente um segmento). Num cliente, ele casa a partir
  # do fim do caminho da base_url (`match_start?`). Na configuração global
  # legada, casa quando seus segmentos aparecem, em ordem e contíguos, no
  # caminho da URL - em qualquer profundidade (`match_path?`),
  # porque a base_url costuma ter prefixo (`/v1/marketplaces/abc/...`):
  #
  #   sellers/:id            casa /v1/sellers/1 e /v1/sellers/1/balances
  #   sellers/:id/balances   casa /v1/sellers/1/balances, não /v1/sellers/1
  #
  # Host e query string são ignorados. Quando mais de um padrão casa, quem
  # decide é a especificidade (ver ParserRegistry).
  class UrlPattern
    PARAM = /\A:[a-zA-Z_][a-zA-Z0-9_]*\z/

    attr_reader :key, :specificity

    # Caminho de uma URL, sem esquema, host, query string e fragmento.
    def self.path_of(url)
      url.to_s
         .sub(%r{\A[a-zA-Z][a-zA-Z0-9+.-]*://[^/?#]*}, '')
         .sub(/[?#].*\z/m, '')
    end

    def initialize(pattern)
      source = pattern.to_s
      segments = source.split('/').reject(&:empty?)
      raise ArgumentError, 'URL pattern cannot be blank' if segments.empty?

      if source.include?('*')
        raise ArgumentError,
              "URL pattern #{source.inspect} uses a wildcard, which is not supported: " \
              'use :param for one segment, and default_parser for everything else'
      end

      params = segments.count { |segment| segment.match?(PARAM) }
      body = segments.map { |segment| segment.match?(PARAM) ? '[^/]+' : Regexp.escape(segment) }.join('/')

      @key = segments.map { |segment| segment.match?(PARAM) ? ':' : segment }.join('/').freeze
      @regex = %r{(?:\A|/)#{body}(?=/|\z)}
      @anchored = %r{\A/?#{body}(?=/|\z)}
      # Menor ganha: mais segmentos, depois menos parâmetros.
      @specificity = [-segments.size, params].freeze
    end

    def match?(url)
      match_path?(self.class.path_of(url))
    end

    def match_path?(path)
      @regex.match?(path)
    end

    # Casa só a partir do início do caminho (já sem o prefixo da base_url). Assim
    # um valor de parâmetro igual ao literal de outra rota (`merchants/sellers/...`)
    # não escolhe o parser dela.
    def match_start?(path)
      @anchored.match?(path)
    end
  end
end
