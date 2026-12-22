# frozen_string_literal: true

module Drasil
  # Pagination helpers and connectivity handling added to Spyke::Relation
  module RelationExtensions
    # Spyke only applies `with_fallback` to its own ConnectionError. Drasil raises
    # its own connectivity errors instead, so the fallback is honoured here.
    CONNECTIVITY_ERRORS = [Drasil::TimeoutError, Drasil::ConnectionFailed].freeze

    # O Spyke entrega o mesmo hash de opções da declaração a toda instância de
    # uma associação, e escreve nele. Cada relação fica com a sua cópia.
    def initialize(klass, options = {})
      super(klass, options.dup)
    end

    # `where`, `page` e `per_page` devolvem um clone. Ele faz a própria
    # requisição: não herda o resultado que a relação original já carregou.
    def initialize_copy(source)
      super
      @options = @options.dup
      remove_instance_variable(:@find_one) if instance_variable_defined?(:@find_one)
      remove_instance_variable(:@find_some) if instance_variable_defined?(:@find_some)
    end

    # Como no Spyke, mas sem alterar a relação que recebeu a chamada.
    def with(uri)
      relation = clone
      options = relation.instance_variable_get(:@options)
      options[:uri] = uri.is_a?(Symbol) ? File.join(options[:uri].to_s, uri.to_s) : uri
      relation
    end

    def find_one
      super
    rescue *CONNECTIVITY_ERRORS => e
      fallback_or_reraise(e, default: nil)
    end

    def find_some
      super
    rescue *CONNECTIVITY_ERRORS => e
      fallback_or_reraise(e, default: [])
    end

    # @return [Integer, nil] The total number of pages reported by the parser
    def total_pages
      metadata[:total_pages]
    end

    # @return [Integer, nil] The current page reported by the parser
    def current_page
      metadata[:page]
    end

    # Há próxima página? Usa `total_pages` e, na falta dele, a flag
    # `has_more`. Sem nenhum dos dois, responde false.
    def next_page?
      total = metadata[:total_pages]
      return page_number(metadata[:page]) < page_number(total) unless total.nil?

      metadata[:has_more] ? true : false
    end

    private

    # Metadado vem da API: um valor não numérico conta como zero.
    def page_number(value)
      Integer(value, exception: false) || 0
    end
  end
end

Spyke::Relation.prepend(Drasil::RelationExtensions)
