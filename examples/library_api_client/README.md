# LibraryApiClient

Exemplo de gem cliente escrita sobre o [Drasil](../../README.md): um cliente, uma classe-base,
um parser padrão e um resource (`Author`). É o que `rake drasil:install` gera, preenchido.

## Uso

No `Gemfile` da aplicação, declare as duas gems com a origem git. Nenhuma delas é publicada no
rubygems.org:

```ruby
gem "drasil", git: "https://github.com/rsv-ink/drasil.git", tag: "v2.0.0"
gem "library_api_client", git: "<repositório desta gem>", tag: "<versão>"
```

Configure uma vez, no boot, com a credencial vinda de fora do código:

```ruby
LibraryApiClient.configure(
  base_url: ENV.fetch("LIBRARY_API_BASE_URL"),
  token: ENV.fetch("LIBRARY_API_TOKEN")
)

LibraryApiClient::Resources::Author.find("123")
```

## Desenvolvimento

```bash
bundle install
bundle exec rspec
```

Não rode `rake release` nem `gem push`: a distribuição é pelo repositório git, com tag.
