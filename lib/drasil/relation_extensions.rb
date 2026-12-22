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

    # Checks if there is a next page
    #
    # Uses `total_pages` when the parser provides it and falls back to a
    # `has_more` flag. Without either, there is no way to know and the answer
    # is false.
    #
    # @return [Boolean]
    def next_page?
      more_after?(metadata[:page])
    end

    # Walks the pages of this relation, one request per page
    #
    # @param start [Integer] The first page to request
    # @param max_pages [Integer, nil] Stop after this many pages, as a safety net
    # @yieldparam page [Spyke::Relation] The relation scoped to one page
    # @return [Enumerator] when no block is given
    #
    # @example
    #   client.sellers.where(status: "active").per_page(100).each_page do |page|
    #     page.each { |seller| sync(seller) }
    #   end
    def each_page(start: 1, max_pages: nil)
      return enum_for(:each_page, start: start, max_pages: max_pages) unless block_given?

      number = start
      fetched = 0

      loop do
        current = page(number)
        yield current

        fetched += 1
        break if max_pages && fetched >= max_pages
        # The requested number is the reference: not every API echoes the page back
        break unless current.send(:more_after?, number)

        number += 1
      end
    end

    private

    def more_after?(page_number)
      total = metadata[:total_pages]
      return page_number.to_i < total.to_i unless total.nil?

      metadata[:has_more] ? true : false
    end
  end
end

Spyke::Relation.prepend(Drasil::RelationExtensions)
