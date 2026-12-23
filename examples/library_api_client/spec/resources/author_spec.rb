require "spec_helper"

RSpec.describe LibraryApiClient::Resources::Author do
  subject(:authors) { described_class }

  describe "#find" do
    context "when author exists" do
      before do
        mock_request(:get, "/authors/1234")
          .to_return(status: 200, body: fixture("authors/200.json"))
      end

      it { expect(authors.find("1234")).to be_a(described_class) }
      it { expect(authors.find("1234").attributes).to match_fixture("authors/200.json") }
    end

    context "when author does not exist" do
      before do
        mock_request(:get, "/authors/1234")
          .to_return(status: 404, body: fixture("authors/404.json"))
      end

      it { expect { authors.find("1234") }.to raise_error(Drasil::ResourceNotFound) }
    end
  end
end
