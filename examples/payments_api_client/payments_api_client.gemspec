# frozen_string_literal: true

require_relative "lib/payments_api_client/version"

Gem::Specification.new do |spec|
  spec.name = "payments_api_client"
  spec.version = PaymentsApiClient::VERSION
  spec.authors = ["Lucas Sousa", "João Alves"]
  spec.email = ["joao.alves@reserva.ink"]

  spec.summary = "Payments API Client"

  # Specify which files should be added to the gem when it is released.
  # The `git ls-files -z` loads the files in the RubyGem that have been added into git.
  spec.files = Dir.chdir(__dir__) do
    `git ls-files -z`.split("\x0").reject do |f|
      (f == __FILE__) || f.match(%r{\A(?:(?:bin|test|spec|features)/|\.(?:git|travis|circleci)|appveyor)})
    end
  end
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.metadata = { "allowed_push_host" => "https://rubygems.pkg.github.com/rsv-ink", "rubygems_mfa_required" => "true" }

  # Vem do repositório git (veja o Gemfile): a aplicação que usar esta gem
  # declara a mesma origem, nunca só o nome.
  spec.add_dependency "drasil", "~> 2.0"
  spec.add_development_dependency "rspec"
end
