module MockHelper
  def mock_request(method, path, base_url: "https://api.example.com")
    WebMock.stub_request(method, "#{base_url}#{path}")
  end

  def fixture(path)
    File.read(File.join("spec/fixtures", path))
  end
end
