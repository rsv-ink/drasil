# frozen_string_literal: true

module PaymentsApiClient
  module Resources
    class Seller < Base
      uri "sellers/(:id)"
    end
  end
end
