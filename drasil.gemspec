# frozen_string_literal: true

require_relative "lib/drasil/version"

Gem::Specification.new do |spec|
  spec.name = "drasil"
  spec.summary = "Base Drasil to create api clients."
  spec.version = Drasil::VERSION
  spec.authors = ["Lucas Sousa", "João Alves"]
  spec.email = ["joao.alves@reserva.ink"]
  spec.homepage = "https://github.com/rsv-ink/drasil"

  spec.metadata = {
    "source_code_uri" => "https://github.com/rsv-ink/drasil",
    "changelog_uri" => "https://github.com/rsv-ink/drasil/blob/main/CHANGELOG.md",
    # A gem é distribuída pelo repositório git. Com o host de push restrito ao da
    # organização, um `gem push` nunca a publica no rubygems.org por engano.
    "allowed_push_host" => "https://rubygems.pkg.github.com/rsv-ink",
    "rubygems_mfa_required" => "true"
  }

  # The oldest Ruby the suite runs on in CI
  spec.required_ruby_version = ">= 3.3.0"

  # Só o que a gem precisa para rodar, mais a documentação. Lista explícita:
  # nada entra no pacote por acidente (exemplos, lockfile, configuração local).
  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["lib/**/{*,.rspec}"].select { |f| File.file?(f) } + %w[README.md CHANGELOG.md]
  end
  spec.require_paths = ["lib"]

  # Drasil overrides parts of Spyke's request pipeline, so the minor is pinned
  spec.add_dependency "spyke", "~> 7.2"
  # Used directly (Faraday.new, middlewares, class_attribute), not only through Spyke
  # Piso testado no CI (gemfiles/faraday_min.gemfile). Abaixo de 2.7.5 a gem nem
  # carrega: Faraday::RequestTimeoutError não existe.
  spec.add_dependency "faraday", ">= 2.7.10", "< 3"
  spec.add_dependency "faraday-multipart", "~> 1.0"
  spec.add_dependency "activesupport", ">= 7.0"
  # O parser é o da biblioteca padrão, direto: o comportamento (limite de
  # profundidade, sem criação de objetos) não muda com o que a aplicação carrega.
  spec.add_dependency "json", ">= 2.3"
  spec.add_development_dependency "rake", "~> 13.0"
  spec.add_development_dependency "rspec"
  spec.add_development_dependency "byebug"
  spec.add_development_dependency "webmock"
  spec.add_development_dependency "bundler-audit"
  spec.add_development_dependency "rubocop"
end
