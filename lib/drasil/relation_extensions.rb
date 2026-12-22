# frozen_string_literal: true

module Drasil
  # Pagination helpers and connectivity handling added to Spyke::Relation
  module RelationExtensions
    # Spyke only applies `with_fallback` to its own ConnectionError. Drasil raises
    # its own connectivity errors instead, so the fallback is honoured here.
    CONNECTIVITY_ERRORS = [Drasil::TimeoutError, Drasil::ConnectionFailed].freeze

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
      return metadata[:page].to_i < total.to_i unless total.nil?

      metadata[:has_more] ? true : false
    end
  end
end

Spyke::Relation.prepend(Drasil::RelationExtensions)
