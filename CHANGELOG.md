# Changelog

Todas as mudanças notáveis neste projeto serão documentadas neste arquivo.

O formato é baseado em [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
e este projeto adere ao [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.0.0] - 2026-12-23

Esta versão troca a configuração global única por **instâncias de cliente**: cada
`Drasil::Client` tem conexão, credenciais, timeouts e parsers próprios, e os resources são
ligados a ele por uma classe-base (`self.drasil_client = CLIENTE`). Várias APIs e várias
versões da mesma API convivem no mesmo processo.

`Drasil.configure` continua funcionando, com aviso de descontinuação, e será removido na 3.0.0.

### Mudanças incompatíveis

Leia esta seção antes de atualizar. O código v1.x continua rodando, mas os comportamentos
abaixo mudaram.

1. **Ruby mínimo 3.3** (era 2.6). **Faraday mínimo 2.7.10** (o gemspec aceitava `>= 2.0`, mas a gem
   não carrega abaixo de 2.7.5).
2. **Timeout e falha de conexão levantam erros do Drasil.** Antes subia
   `Spyke::ConnectionError`; agora sobe `Drasil::TimeoutError`, `Drasil::ConnectionFailed`
   (a conexão não abriu, inclui `open_timeout`) ou `Drasil::SSLError`. Todos são
   `Faraday::Error`. Troque `rescue Spyke::ConnectionError` por essas classes. O
   `with_fallback` do Spyke continua funcionando.
3. **O parser mais específico ganha, também no `Drasil.configure`.** Antes ganhava o primeiro
   padrão registrado que casasse. Com `authors/:id/books` e `authors/:id/books/history`
   registrados nessa ordem, a URL de `history` ia para o parser do primeiro; agora vai para o
   seu. Se você tem dois padrões que casam com a mesma URL, confira o resultado.
4. **Padrões de parser são segmentos inteiros.** `/users` não combina mais com
   `/users_backup`. O casamento continua sendo por prefixo: `/users` combina com
   `/users/1/posts`. **`*` não é mais aceito** (levanta `ArgumentError`): use `:param` para um
   segmento e `default_parser` para o resto.
5. **Caminhos que saem da API são recusados.** Um caminho de requisição que leve a outro
   esquema, host ou porta, ou que tenha um segmento `.` ou `..` (inclusive como id em `find`,
   `destroy` ou numa associação), levanta `Drasil::Error` antes de qualquer envio.
6. **Erros HTTP não carregam mais os dados da requisição.** `e.response[:request]` traz só
   verbo, URL sem query string e os nomes dos headers, com os valores como `[FILTERED]`; o
   corpo e os parâmetros enviados saíram. A mensagem do erro traz a URL sem query string.
7. **`Drasil::ParsingError` tem mensagem fixa**, sem trecho do corpo da resposta.
8. **`page(n)` / `per_page(n)` sem configuração** geravam a chave `nil` (`?=2` na URL) e agora
   usam `:page` / `:per_page`.
9. **`with_headers` valida os headers**: nome que não é um token HTTP, ou valor com quebra de
   linha, levanta `ArgumentError`.
10. **Uploads com quebra de linha no `content_type`**, ou com aspas ou quebra de linha no nome
    do campo, levantam `Drasil::Error`.
11. **`base_url` com `usuario:senha@` é recusada** em `Drasil::Client.new`. Mande a credencial
    em `headers`.
12. **`destroy`, `put`, `patch` e `delete` num registro sem id levantam `Drasil::RecordNotFound`**
    quando a `uri` da classe, ou o caminho explícito da ação (`delete("users/:id")`), tem a chave
    primária. Antes iam para o caminho da coleção
    (`User.destroy(nil)` mandava `DELETE /users`).
13. **Classe de resource sem nome, ligada a um cliente, levanta `Drasil::Error`.** Classe sem
    cliente, num processo sem `Drasil.configure`, também (antes era `NoMethodError`).
14. **Respostas 3xx levantam `Drasil::RedirectError`.** Antes um redirecionamento era tratado
    como sucesso: um `destroy` respondido com 302 voltava sem erro, como se tivesse apagado.
    Redirecionamentos continuam não sendo seguidos.
15. **Dependências de runtime declaradas:** `spyke ~> 7.2`, `faraday >= 2.7.10, < 3`,
    `faraday-multipart ~> 1.0`, `activesupport >= 7.0`, `json >= 2.3`. Antes só `spyke`, sem
    restrição. O JSON é decodificado pela biblioteca padrão; `multi_json` não é mais usado.

Diferenças menores de contrato:

- `Drasil::Config.parsers` devolve `{}` em vez de `nil` antes do primeiro `add_parser`.
- `Drasil::Config.parse` sem padrão correspondente levanta `Drasil::ParserNotFoundError` (que
  é `StandardError`) em vez de um `StandardError` cru.
- `find` com id em branco, ou com resposta de sucesso sem dados, levanta
  `Drasil::RecordNotFound`. A classe herda de `Spyke::ResourceNotFound`, então os `rescue`
  existentes continuam funcionando.
- 402 e 429 levantam `Drasil::PaymentRequiredError` e `Drasil::TooManyRequestsError`. As duas
  herdam de `Drasil::ClientError`, que é o que esses status levantavam antes.
- `config.include_root_in_json` continua sem efeito no corpo, como na v1.x, e agora avisa.
  Declare `include_root_in_json` na classe do resource.
- Refinar uma relação já carregada (`relation.where(...)`, `.page(n)`) faz uma requisição
  nova; antes devolvia o resultado antigo. `association.with(uri)` vale só para aquela relação;
  antes alterava a associação para o processo inteiro.

### Adicionado

- **`Drasil::Client`** — um cliente por API: `base_url`, `headers`, `ssl_options`,
  `proxy_options`, `timeout`, `open_timeout`, nomes de paginação, `default_parser`, `parsers` e
  `middlewares`, com bloco opcional para `add_parser` e `add_middleware`. `name:` identifica o
  cliente na instrumentação. `inspect` e `to_json` mostram só nome e `base_url`.
- **Ligação de classes nomeadas**: `self.drasil_client = CLIENTE` numa classe-base de
  resources. `Model.find`, `Model.where` etc. ficam como estão.
- **`default_parser:`** — parser usado quando nenhum caminho registrado casa.
- **`timeout` e `open_timeout`**, também como `config.timeout` / `config.open_timeout` no
  `Drasil.configure`.
- **`with_headers(...) { }`** no cliente e nos resources — headers que valem só para as
  requisições do bloco, isolados por cliente e por fiber. Substituem o header de mesmo nome do
  cliente, com chave em string ou símbolo.
- **Erros**
  - `Drasil::Failure`, módulo incluído em toda exceção do Drasil (`rescue Drasil::Failure`).
  - `e.body` nos erros HTTP: o corpo já decodificado. O status continua em `e.response_status`.
  - `Drasil::PaymentRequiredError` (402), `Drasil::TooManyRequestsError` (429),
    `Drasil::RecordNotFound` e `Drasil::ParserNotFoundError`.
- **`Drasil::Result`** — devolvido por `Model.request`, com `status`, `headers`, `data` e
  `metadata`, para ações customizadas.
- **Instrumentação** — evento `request.drasil` no `ActiveSupport::Notifications`, com
  `:client`, `:resource`, `:method`, `:path`, `:url` e `:status` (preenchido também em falha).
  Sem headers, corpo ou query string.
- **Paginação** — `total_pages`, `current_page` e `next_page?` (que aceita `has_more` quando o
  parser não informa `total_pages`).
- **`Drasil::Config.reset!`** — limpa a configuração global, útil entre testes.
- **CI** em GitHub Actions, com as mesmas tarefas `rake` usadas localmente: lint (RuboCop, cops
  de lint e segurança), `bundle-audit`, testes em Ruby 3.3 e 3.4, testes com o Faraday mínimo
  do gemspec, suíte do exemplo contra o código do PR e montagem do pacote. Execução semanal
  agendada e Dependabot para gems e actions.

### Segurança

Resultado da auditoria de segurança feita antes do lançamento.

- Requisições não saem mais do esquema, host e porta da `base_url`. Antes, um caminho como
  `https://outro-host/x` ou `//outro-host/x` numa ação customizada era enviado ao outro host
  com os headers do cliente, inclusive a credencial.
- Ids e caminhos com `.` ou `..` são recusados. Antes, `find("..")` pedia a coleção pai e
  `destroy` num registro de id `..` mandava `DELETE` para ela.
- `destroy`, `put`, `patch` e `delete` sem id não chegam mais à coleção: `Model.destroy(params[:id])`
  com o parâmetro ausente mandava `DELETE` para a coleção inteira.
- Query string não aparece mais em mensagem de erro, em `inspect` do cliente nem nos eventos
  `request.drasil` / `request.spyke`.
- Erros HTTP não guardam mais os headers nem o corpo da requisição, então não levam a
  credencial para logs e rastreadores de erro.
- `with_headers(x_api_key: ...)` não substituía o header `X-API-Key` do cliente: a requisição
  saía com a credencial padrão e um segundo header. Agora substitui, e o bloco mais interno
  ganha.
- A documentação dizia que `timeout` limitava a requisição inteira. Ele vale por leitura ou
  escrita no socket; o texto foi corrigido.
- O JSON das respostas passa a ser decodificado sempre pela biblioteca padrão, com limite de
  100 níveis. Com outro decodificador carregado na aplicação (Oj, por exemplo), um corpo
  pequeno e muito aninhado levantava `SystemStackError`, que escapa de `rescue StandardError`.
- Num cliente, os padrões de parser casam a partir do fim do caminho da `base_url`, e não em
  qualquer profundidade: um id igual ao nome de outro recurso (`publishers/authors/reviews`)
  não escolhe mais o parser desse recurso.
- Uma chave `drasil_client` na resposta da API não alcança mais a ligação da classe.
- O gerador não segue link simbólico nem sobrescreve arquivo no destino.
- As instruções de instalação declaram a origem git e uma tag; os gemspecs restringem o host
  de push e exigem MFA.
- Dependências atualizadas no `Gemfile.lock` por avisos de segurança: faraday 2.17.0,
  addressable 2.10.0, uri 1.1.4, activesupport 8.1.4.1, concurrent-ruby 1.3.8, json 3.3.1.

### Modificado

- `Drasil::JSONParser` aceita `client:` e usa a tabela de parsers dele; sem cliente, usa
  `Drasil::Config`.
- A conexão de um cliente é montada no `new` e não muda depois. `add_middleware` fora do bloco
  do `new` levanta `Drasil::Error`.
- Registrar o mesmo caminho com um parser diferente levanta `ArgumentError`, em vez de
  substituir o anterior em silêncio.
- Padrões de URL são compilados uma vez, no registro, e não a cada resposta.
- O exemplo em `examples/` foi renomeado para `library_api_client` e migrado para a API v2.

### Descontinuado

- **`Drasil.configure`** e o uso global de `Drasil::Config`. Use `Drasil::Client.new`. Serão
  removidos na 3.0.0.

### Corrigido

- `next_page?` levantava `ArgumentError` quando o parser não devolvia `total_pages`, ou
  devolvia um valor não numérico.
- Corpo de resposta vazio (204 e afins) levantava `MultiJson::ParseError`; JSON malformado
  agora vira `Drasil::ParsingError`.
- `Drasil.configure` sem `headers` levantava `NoMethodError`.
- `Drasil::Config.add_middleware` levantava `NoMethodError` em toda chamada.
- `.byebug_history` era versionado e publicado junto com a gem.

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
