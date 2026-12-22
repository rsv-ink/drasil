# Changelog

Todas as mudanças notáveis neste projeto serão documentadas neste arquivo.

O formato é baseado em [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
e este projeto adere ao [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.0.0] - Não lançado

Esta versão troca a configuração global única por **instâncias de cliente**: cada
`Drasil::Client` tem configuração, conexão, parsers e resources próprios, o que permite usar
várias APIs, várias versões da mesma API e vários tenants ao mesmo tempo.

`Drasil.configure` continua funcionando, com aviso de descontinuação, e será removido na 3.0.0.

### Mudanças incompatíveis

Leia esta seção antes de atualizar. O código v1.x continua rodando, mas os comportamentos
abaixo mudaram.

1. **Ruby mínimo 3.2** (era 2.6).
2. **Timeout e falha de conexão levantam erros do Drasil.** Antes subia
   `Spyke::ConnectionError`; agora sobe `Drasil::TimeoutError` (a resposta não chegou no
   `timeout`), `Drasil::ConnectionFailed` (a conexão não abriu, inclui `open_timeout`) ou
   `Drasil::SSLError`. Todos são `Faraday::Error`. Troque `rescue Spyke::ConnectionError` por
   essas classes. O `with_fallback` do Spyke continua funcionando.
3. **O parser mais específico ganha, também no `Drasil.configure`.** Antes ganhava o primeiro
   padrão registrado que casasse. Com `sellers/:id/balances` e `sellers/:id/balances/history`
   registrados nessa ordem, a URL de `history` ia para o parser do primeiro; agora vai para o
   seu. Se você tem dois padrões que casam com a mesma URL, confira o resultado — código que
   compensava o parser errado pode precisar de ajuste.
4. **`parser_path` não casa mais no meio de um segmento.** `/users/*` não combina mais com
   `/usersXYZ` nem `/admin/users_backup`; `/users` não combina mais com `/users_backup`. O
   casamento continua sendo por prefixo: `/users` segue combinando com `/users/1/posts`.
5. **`config.include_root_in_json = true` passa a ter efeito.** Na v1.x a flag era ignorada e o
   corpo saía sempre sem root. Agora ela é aplicada às classes que não estão ligadas a um
   cliente e que não declararam `include_root_in_json` por conta própria. Para manter o corpo
   da v1.x, remova a flag ou defina `false`.
6. **`page(n)` / `per_page(n)` sem configuração** geravam a chave `nil` (`?=2` na URL) e agora
   usam `:page` / `:per_page`.
7. **Dependências de runtime declaradas:** `spyke ~> 7.2`, `faraday >= 2.0, < 3`,
   `faraday-multipart ~> 1.0`, `activesupport >= 7.0`. Antes só `spyke`, sem restrição.

Diferenças menores de contrato:

- `Drasil::Config.parsers` devolve `{}` em vez de `nil` antes do primeiro `add_parser`.
- `Drasil::Config.parse` sem padrão correspondente levanta `Drasil::ParserNotFoundError` (que
  é `StandardError`) em vez de um `StandardError` cru.
- `find` com id em branco, ou com resposta de sucesso sem dados, levanta
  `Drasil::RecordNotFound`. A classe herda de `Spyke::ResourceNotFound`, então os `rescue`
  existentes continuam funcionando.
- 402 e 429 levantam `Drasil::PaymentRequiredError` e `Drasil::TooManyRequestsError`. As duas
  herdam de `Drasil::ClientError`, que é o que esses status levantavam antes.

### Adicionado

- **`Drasil::Client`** — cliente isolado, com `base_url`, `headers`, `ssl_options`,
  `proxy_options`, paginação e `include_root_in_json` por instância.
  - `register_resource(name, klass, parser:, parser_path:)` e acesso por `client.<name>`.
  - Bloco de configuração (`add_parser`, `add_middleware`) executado antes de montar a conexão.
  - **`timeout:` e `open_timeout:`**. Também disponíveis como `config.timeout` /
    `config.open_timeout` no `Drasil.configure`.
  - **`name:`**, que identifica o cliente na instrumentação.
  - **`with_headers(...) { }`** — headers que valem só para as requisições do bloco, isolados
    por cliente e por thread. Também em `Model.with_headers`.
  - **Declaração na classe**: `resource` e `parser` em subclasses de `Drasil::Client`,
    registrados em toda instância.
- **Ligação direta de classes nomeadas**: `self.drasil_client = client` numa classe-base de
  resources mantém todas as chamadas `Model.find` e permite um cliente diferente por classe.
- **`Drasil::Client::Context`** — configuração, parsers, middlewares e resources do cliente.
- **`Drasil::ConfigResolver`** — resolve configuração na ordem cliente → global → default.
- **Erros**
  - `Drasil::Failure`, módulo incluído em toda exceção do Drasil (`rescue Drasil::Failure`).
  - `status`, `body` (JSON já parseado) e `raw_body` nos erros HTTP.
  - `Drasil::PaymentRequiredError` (402) e `Drasil::TooManyRequestsError` (429).
  - `Drasil::RecordNotFound`, `Drasil::ParserNotFoundError`,
    `Drasil::ResourceNotRegisteredError` e `Drasil::ConfigurationError`.
- **`Drasil::Result`** — devolvido por `Model.request`, com `status`, `headers`, `success?`,
  `data` e `metadata`, para ações customizadas.
- **Instrumentação** — evento `request.drasil` no `ActiveSupport::Notifications`, com
  `:client`, `:resource`, `:method`, `:path`, `:url` e `:status` (preenchido também em falha).
- **Paginação** — `each_page(start:, max_pages:)` em relations e classes; `next_page?` aceita
  `has_more` quando o parser não informa `total_pages`.
- **`Drasil::Config.reset!`** — limpa a configuração global, útil entre testes.
- **CI** em GitHub Actions: Ruby 3.2, 3.3 e 3.4, jobs de unit e integration e a suíte do
  exemplo rodando contra o código do PR.

### Modificado

- `Drasil::Base` resolve conexão e nomes de paginação pelo cliente ao qual a classe está
  ligada, caindo para a configuração global e depois para o default.
- `Drasil::JSONParser` aceita `client:` e usa o registro de parsers dele; sem cliente, usa
  `Drasil::Config`.
- Configurações de conexão de um cliente (`base_url`, `headers`, `ssl_options`,
  `proxy_options`, `timeout`, `open_timeout`, middlewares) não podem mais ser alteradas depois
  que o cliente é construído: levantam `Drasil::ConfigurationError`, em vez de aceitar um valor
  que a conexão nunca usaria.
- Registrar o mesmo `parser_path` com um parser diferente levanta `ArgumentError`, em vez de
  substituir o anterior em silêncio.
- Registrar um resource com nome que já é método do cliente (`config`, `connection`...)
  levanta `ArgumentError`, em vez de criar um resource inalcançável.
- Padrões de URL são compilados uma vez e reutilizados, em vez de a cada resposta.
- O exemplo em `examples/` foi renomeado para `payments_api_client` e migrado para a API v2.

### Descontinuado

- **`Drasil.configure`** e o uso global de `Drasil::Config`. Use `Drasil::Client.new`. Serão
  removidos na 3.0.0.

### Corrigido

- `next_page?` levantava `ArgumentError` quando o parser não devolvia `total_pages`.
- Corpo de resposta vazio (204 e afins) levantava `MultiJson::ParseError`; JSON malformado
  agora vira `Drasil::ParsingError`.
- `Drasil.configure` sem `headers` levantava `NoMethodError`.
- `Drasil::Config.add_middleware` levantava `NoMethodError` em toda chamada.
- `.byebug_history` era versionado e publicado junto com a gem.

### Removido

- Nada da API pública da v1.x foi removido.

## [1.0.3] - 2026-01-21

### Adicionado

- Classes `Drasil::ClientError` e `Drasil::ServerError`, que o middleware de erro referenciava
  sem que existissem.
- Testes para `ProxyAuthError` e `RequestTimeoutError`.

## [1.0.2] - 2025-11-04

### Adicionado

- Configuração de SSL/TLS (`ssl_options`) e de proxy (`proxy_options`).
- Melhorias nos templates e no sistema de instalação.

### Modificado

- `frozen_string_literal` nos arquivos da gem.

## [1.0.1] - 2025-09-15

### Corrigido

- Importação das rake tasks.
- Compatibilidade com Rails.

## [1.0.0] - 2025-09-15

- Lançamento inicial: `Drasil.configure`, `Drasil::Base` sobre o Spyke, parsers por padrão de
  URL, paginação e classes de erro por status HTTP.
