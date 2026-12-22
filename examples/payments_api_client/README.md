# PaymentsApiClient

Exemplo de gem cliente escrita sobre o [Drasil](../../README.md): um cliente, uma classe-base,
um parser padrão e um resource (`Seller`). É o que `rake drasil:install` gera, preenchido.

## Uso

No `Gemfile` da aplicação, declare as duas gems com a origem git. Nenhuma delas é publicada no
rubygems.org:

```ruby
gem "drasil", git: "https://github.com/rsv-ink/drasil.git", tag: "v2.0.0"
gem "payments_api_client", git: "<repositório desta gem>", tag: "<versão>"
```

Configure uma vez, no boot, com a credencial vinda de fora do código:

```ruby
PaymentsApiClient.configure(
  base_url: ENV.fetch("PAYMENTS_API_BASE_URL"),
  token: ENV.fetch("PAYMENTS_API_TOKEN")
)

PaymentsApiClient::Resources::Seller.find("123")
```

## Desenvolvimento

```bash
bundle install
bundle exec rspec
```

Não rode `rake release` nem `gem push`: a distribuição é pelo repositório git, com tag.
