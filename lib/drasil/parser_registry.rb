# frozen_string_literal: true

module Drasil
  # Tabela de parsers de um cliente (ou da configuração global legada).
  #
  # A tabela é ordenada uma vez, no registro, e não a cada resposta. O padrão
  # mais específico ganha, independente da ordem de registro; empate mantém a
  # ordem de registro. Sem padrão que case, vale o parser padrão, se houver.
  class ParserRegistry
    Route = Struct.new(:path, :pattern, :parser, :position)

    attr_reader :default

    def initialize
      @routes = [].freeze
      @default = nil
      @lock = Mutex.new
    end

    def default=(parser_class)
      ensure_parser!(parser_class) unless parser_class.nil?
      @default = parser_class
    end

    def add(path, parser_class)
      ensure_parser!(parser_class)
      pattern = UrlPattern.new(path)

      @lock.synchronize do
        existing = @routes.find { |route| route.pattern.key == pattern.key }

        if existing.nil?
          route = Route.new(path.to_s, pattern, parser_class, @routes.size)
          # Troca a lista inteira: quem está lendo continua com a anterior.
          @routes = (@routes + [route]).sort_by { |r| [r.pattern.specificity, r.position] }.freeze
        elsif existing.parser != parser_class
          raise ArgumentError,
                "Path #{path.inspect} is already handled by #{existing.parser}; " \
                "registering #{parser_class} would silently replace it"
        end
      end

      true
    end

    def find(url)
      path = UrlPattern.path_of(url)
      route = @routes.find { |candidate| candidate.pattern.match_path?(path) }

      # A mensagem leva só o caminho: query string pode carregar credencial.
      route&.parser || @default || raise(ParserNotFoundError, "No parser found for path: #{path}")
    end

    def parse(url, response)
      find(url).new(response).parse
    end

    def to_h
      @routes.sort_by(&:position).to_h { |route| [route.path, route.parser] }
    end

    def empty?
      @routes.empty? && @default.nil?
    end

    private

    def ensure_parser!(parser_class)
      raise ArgumentError, 'Parser cannot be nil' if parser_class.nil?
      raise ArgumentError, 'Parser is not a parser' unless parser_class.is_a?(Class) && parser_class < Parser
    end
  end
end
