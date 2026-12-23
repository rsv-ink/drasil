# frozen_string_literal: true

module LibraryApiClient
  module Resources
    class Author < Base
      uri "authors/(:id)"
    end
  end
end
