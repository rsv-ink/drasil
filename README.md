# Drasil

**Drasil** é a base para escrever clientes de API em Ruby com uma interface parecida com a do
ActiveRecord. Fica sobre o [Spyke](https://github.com/balvig/spyke) e o
[Faraday](https://github.com/lostisland/faraday) e acrescenta o que toda integração precisa:
um cliente por API, parsers de resposta, erros por status, timeouts, headers por requisição,
paginação e instrumentação.

Cada integração (uma API de cobrança, um CRM...) é um `Drasil::Client` próprio. Vários clientes
convivem no mesmo processo sem dividir conexão, credencial nem parsers.

## Sumário

- [Instalação](#instalação)
- [Início rápido](#início-rápido)
- [Cliente](#cliente)
- [Resources](#resources)
- [Parsers](#parsers)
- [Erros](#erros)
- [Timeouts](#timeouts)
- [Headers por requisição](#headers-por-requisição)
- [Paginação](#paginação)
- [Ações customizadas](#ações-customizadas)
- [Uploads](#uploads)
- [Instrumentação](#instrumentação)
- [Várias APIs e várias versões](#várias-apis-e-várias-versões)
- [Segurança](#segurança)
- [Gerador](#gerador)
- [Uso legado (v1.x)](#uso-legado-v1x)
- [Testes](#testes)

## Instalação

A gem é distribuída pelo repositório git, não pelo rubygems.org. Declare sempre a origem e
uma tag:

```ruby
gem "drasil", git: "https://github.com/rsv-ink/drasil.git", tag: "v2.0.0"
```

Não use `gem "drasil"` sem `git:` nem `gem install drasil`: sem origem, o Bundler procura o
nome no registro público, que não é a fonte desta gem.

Requer Ruby 3.3 ou mais novo.

## Início rápido

```ruby
# 1. Um parser: transforma o corpo da resposta em [dados, metadados]
class Library::DefaultParser < Drasil::Parser
  def parse
    [@response[:data], { page: @response[:page], total_pages: @response[:total_pages] }]
  end
end

# 2. Um cliente por API, criado uma vez no boot
LIBRARY = Drasil::Client.new(
  name: :library,
  base_url: ENV.fetch("LIBRARY_API_URL"),
  headers: { "Authorization" => "Bearer #{ENV.fetch("LIBRARY_API_TOKEN")}" },
  open_timeout: 5,
  timeout: 20,
  default_parser: Library::DefaultParser
)

# 3. Uma classe-base ligada ao cliente, e os resources
class Library::Base < Drasil::Base
  self.drasil_client = LIBRARY
end

class Library::Author < Library::Base
  uri "authors/(:id)"
end

# 4. Usar
author = Library::Author.find("123")
Library::Author.where(status: "active").to_a
Library::Author.create(name: "Ana")
author.update(name: "Ana Maria")
author.destroy
```

## Cliente

```ruby
Drasil::Client.new(
  base_url: "https://api.example.com/v1",   # obrigatório
  name: :library,                           # identifica o cliente na instrumentação
  headers: { "Authorization" => token },     # enviados em toda requisição
  open_timeout: 5,                           # segundos para abrir a conexão
  timeout: 20,                               # segundos para cada leitura/escrita (veja Timeouts)
  ssl_options: { ca_file: "/etc/ssl/ca.pem" },             # repassado ao Faraday (`ssl:`)
  proxy_options: { uri: "http://proxy.example.com:8080" }, # repassado ao Faraday (`proxy:`)
  page_query_name: :page,                    # nome do parâmetro de página
  per_page_query_name: :limit,               # nome do parâmetro de tamanho da página
  default_parser: Library::DefaultParser,   # usado quando nenhum caminho casa
  parsers: { "authors/:id/books" => Library::BookParser },
  middlewares: [MyMiddleware, [OtherMiddleware, { option: 1 }]]
)
```

A conexão é montada no `new` e não muda depois. Parsers podem ser registrados a qualquer
momento com `client.add_parser(caminho, Parser)`; middlewares, só dentro do bloco do `new`:

```ruby
Drasil::Client.new(base_url: url, default_parser: DefaultParser) do |client|
  client.add_parser "authors/:id/books", BookParser
  client.add_middleware Faraday::Response::Logger, Rails.logger, { headers: false, bodies: false }
end
```

Regras do cliente:

- **Credenciais vão em `headers`.** Uma `base_url` com `usuario:senha@` é recusada.
- **Um cliente por API, por processo.** Crie no boot e guarde numa constante. Para uma
  credencial que muda por requisição (um tenant, um token de usuário), use
  [`with_headers`](#headers-por-requisição); não troque `drasil_client` em tempo de execução.
- `client.inspect` e `client.to_json` mostram só `name` e `base_url` (sem query string). Os
  headers nunca são impressos.
- TLS é verificado por padrão. Não passe `ssl_options: { verify: false }` fora de teste.
- Como todo cliente Faraday, o Drasil respeita `http_proxy`/`https_proxy` do ambiente quando
  `proxy_options` não é dado.

## Resources

Um resource é uma classe que herda da classe-base da integração. Tudo o que o Spyke oferece
vale aqui: `uri`, `attributes`, `where`, escopos, associações, `find`, `create`, `update`,
`destroy`, `with_fallback`.

```ruby
class Library::Author < Library::Base
  uri "authors/(:id)"
  attributes :id, :name, :email

  has_many :documents, class_name: "Library::Document", uri: "authors/:author_id/documents/(:id)"
  scope :active, -> { where(status: "active") }
end
```

- A classe precisa de nome (uma constante). Uma classe anônima ligada a um cliente levanta
  `Drasil::Error` na primeira requisição.
- Uma classe sem cliente, num processo que não chamou `Drasil.configure`, levanta
  `Drasil::Error` dizendo o que falta.
- `destroy`, `put`, `patch` e `delete` num registro sem id levantam `Drasil::RecordNotFound`, em
  vez de ir para o caminho da coleção. Um resource sem a chave primária na `uri` (um singleton,
  `uri "profile"`) não é afetado. Numa ação com caminho explícito (`delete("users/:id")`), vale o
  mesmo quando esse caminho tem a chave primária.
- O corpo das requisições sai **sem root** (`{"name":"Ana"}`). Se a API espera root, declare
  na classe: `include_root_in_json true` (usa o nome da classe) ou `include_root_in_json :author`.
- Associações usam o cliente da classe associada. Se ela estiver ligada a outro cliente, a
  requisição vai para a outra API, com a outra credencial.

### Filtros não são confirmação

`where(filtro).find(id)` monta o registro a partir do filtro e põe a resposta por cima. Se a API
ignora o filtro e não devolve aquela chave, o registro sai com o valor **que você passou**:

```ruby
post = Post.where(user_id: current_user.id).find(params[:id])
post.user_id == current_user.id   # verdadeiro mesmo que o post seja de outra pessoa
```

Não use um atributo assim como prova de dono ou de estado: confira um campo que a API devolve,
ou use uma rota que a própria API restringe (`users/:user_id/posts/:id`). Um `save` nesse
registro também manda o filtro de volta no corpo. `where(filtro).to_a` não tem esse efeito.

### Atributos vindos de fora

`create`, `update` e `new` recebem um hash de atributos. Algumas chaves não são dados:
`id` (ou a `primary_key` da classe) decide entre `POST` e `PUT` e entra na URL, e o nome de
uma variável da `uri` (`author_id`, por exemplo) escolhe o recurso pai. **Nunca repasse
`params` de uma requisição web direto.** Liste as chaves permitidas:

```ruby
Library::Author.create(params.require(:author).permit(:name, :email).to_h)
```

## Parsers

Um parser recebe o corpo já decodificado (chaves como símbolos) em `@response` e devolve
`[dados, metadados]`. `dados` é um hash (um registro) ou um array (uma coleção).

```ruby
class Library::BookParser < Drasil::Parser
  def parse
    [@response[:items], { total_pages: @response[:total_pages], page: @response[:page] }]
  end
end
```

O cliente escolhe o parser pelo **caminho** da URL:

- Um padrão é feito de segmentos literais (`authors`) e parâmetros (`:id`, exatamente um
  segmento). `authors/:id/books` casa com `/v1/authors/1/books`.
- O padrão é relativo à `base_url` e casa por prefixo: com `base_url` terminando em `/v1`,
  `authors/:id` casa com `/v1/authors/1` e com `/v1/authors/1/books`, mas não com
  `/v1/publishers/authors/reviews`. Um id igual ao nome de outro recurso não troca o parser.
  (No `Drasil.configure` legado o padrão continua casando em qualquer profundidade.)
- Quando mais de um padrão casa, ganha o mais específico (mais segmentos, depois menos
  parâmetros), independente da ordem de registro.
- Sem padrão que case, vale o `default_parser`. Sem ele, `Drasil::ParserNotFoundError`.
- `*` não é aceito: use `:param` para um segmento e `default_parser` para o resto.
- Registrar o mesmo caminho com outro parser levanta `ArgumentError`.

**Falha com status 2xx.** Algumas APIs respondem 200 com um corpo de erro
(`{"error": {...}}`). O Drasil só conhece o status: para ele isso é sucesso, e `save`/`destroy`
voltam sem erro. Se a sua API faz isso, o parser é o lugar de tratar: levante uma exceção
(uma subclasse de `Drasil::Error`) quando o corpo descrever uma falha.

Respostas sem corpo (204) chegam com `data` igual a `nil`. Um corpo que não é JSON válido, que
passa de 100 níveis de aninhamento ou que tem bytes inválidos levanta `Drasil::ParsingError`.

## Erros

Toda exceção do Drasil inclui o módulo `Drasil::Failure`:

```ruby
begin
  Library::Author.find("123")
rescue Drasil::ResourceNotFound
  nil                                  # 404
rescue Drasil::ClientError => e
  e.response_status                    # 402
  e.body                               # corpo já decodificado: { error: { ... } }
rescue Drasil::TimeoutError, Drasil::ConnectionFailed
  # a API não respondeu
rescue Drasil::Failure => e
  # qualquer outra falha do Drasil
end
```

| Situação | Classe | Herda de |
|---|---|---|
| 400 | `Drasil::BadRequestError` | `Faraday::BadRequestError` |
| 401 | `Drasil::UnauthorizedError` | `Faraday::UnauthorizedError` |
| 402 | `Drasil::PaymentRequiredError` | `Drasil::ClientError` |
| 403 | `Drasil::ForbiddenError` | `Faraday::ForbiddenError` |
| 404 | `Drasil::ResourceNotFound` | `Faraday::ResourceNotFound` |
| 407 | `Drasil::ProxyAuthError` | `Faraday::ProxyAuthError` |
| 408 | `Drasil::RequestTimeoutError` | `Faraday::RequestTimeoutError` |
| 409 | `Drasil::ConflictError` | `Faraday::ConflictError` |
| 422 | `Drasil::UnprocessableEntityError` | `Faraday::UnprocessableEntityError` |
| 429 | `Drasil::TooManyRequestsError` | `Drasil::ClientError` |
| outro 4xx | `Drasil::ClientError` | `Faraday::ClientError` |
| 3xx (redirecionamentos não são seguidos) | `Drasil::RedirectError` | `Faraday::Error` |
| 5xx | `Drasil::ServerError` | `Faraday::ServerError` |
| leitura ou escrita passou do `timeout` | `Drasil::TimeoutError` | `Faraday::TimeoutError` |
| conexão não abriu (inclui `open_timeout`) | `Drasil::ConnectionFailed` | `Faraday::ConnectionFailed` |
| falha no TLS | `Drasil::SSLError` | `Faraday::SSLError` |
| corpo inválido numa resposta de sucesso | `Drasil::ParsingError` | `Faraday::ParsingError` |
| `find` sem id, ou resposta de sucesso sem dados | `Drasil::RecordNotFound` | `Spyke::ResourceNotFound` |
| nenhum parser para o caminho | `Drasil::ParserNotFoundError` | `Drasil::Error` |
| uso incorreto (caminho recusado, classe sem cliente...) | `Drasil::Error` | `StandardError` |

`e.body` devolve o corpo decodificado, a string crua quando não é JSON, ou `nil` quando vazio.

**O que o erro carrega.** A mensagem traz o status, o verbo e a URL **sem query string**.
`e.response` traz status, headers e corpo da *resposta*; da *requisição*, só verbo, URL sem
query string e os nomes dos headers, com os valores trocados por `[FILTERED]`. O corpo enviado
não é guardado. Assim um erro pode ir para o log ou para um rastreador de erros sem levar token nem dado de
cartão. O corpo da resposta continua lá: se a API devolve dado sensível em erro, filtre antes
de registrar.

## Timeouts

- `open_timeout`: segundos para abrir a conexão. Estourar levanta `Drasil::ConnectionFailed`.
- `timeout`: segundos para **cada leitura ou escrita no socket** (comportamento do adapter
  Net::HTTP). Estourar levanta `Drasil::TimeoutError`.

`timeout` **não é um limite para a requisição inteira**. Uma API que responde aos poucos,
sem nunca ficar parada mais que o `timeout`, pode segurar a thread por mais tempo. Quem
precisa de um teto total (um job, um endpoint com SLA) põe o próprio prazo por fora.

Sem nenhum dos dois, vale o padrão do adapter (60 s). Configure sempre.

## Headers por requisição

```ruby
LIBRARY.with_headers("Idempotency-Key" => key) do
  Library::Review.create(amount: 1000)
end

# o mesmo, a partir de um resource
Library::Review.with_headers("X-Tenant-Token" => tenant.token) { Library::Review.find(id) }
```

- Os headers valem para **todo resource do mesmo cliente** enquanto o bloco roda, e só para
  ele: outro cliente não os recebe.
- Substituem o header de mesmo nome do cliente, com a chave em string ou símbolo
  (`x_api_key:` vira `X-Api-Key`) e em qualquer caixa. Em blocos aninhados, o mais interno
  ganha.
- Valem para a fiber atual (portanto, para a thread atual). Outra thread, ou um
  `Enumerator#next`, não os enxerga.
- Valem só para requisições feitas **antes do bloco terminar**. Uma relação é lazy: carregue
  dentro do bloco (`.to_a`), senão a requisição sai depois, sem os headers.
- Nome de header inválido ou valor com quebra de linha levanta `ArgumentError`. Mesmo assim,
  não monte o hash a partir de entrada de usuário: quem escolhe o nome de um header pode
  trocar o `Authorization`.

## Paginação

```ruby
relation = Library::Author.page(2).per_page(50)   # usa os nomes de parâmetro do cliente
relation.to_a
relation.current_page   # metadata[:page]
relation.total_pages    # metadata[:total_pages]
relation.next_page?     # por total_pages; sem ele, por metadata[:has_more]
```

Os metadados vêm do parser. Para percorrer tudo, ponha sempre um teto, porque quem diz se há
próxima página é a API:

```ruby
page = 1
loop do
  relation = Library::Author.page(page)
  relation.each { |author| handle(author) }
  break unless relation.next_page? && (page += 1) <= 200
end
```

## Ações customizadas

`request` é a porta para o que não cabe em `find`/`create`/`update`/`destroy`. Devolve um
`Drasil::Result` com `status`, `headers`, `data` e `metadata`.

```ruby
class Library::Loan < Library::Base
  uri "loans/(:id)"

  def self.suspend(id)
    path = Spyke::Path.new("loans/:id/suspend", id: id)
    result = request(:post, path)
    result.status == 204 ? true : new_instance_from_result(result)
  end
end
```

- Verbos aceitos: `:get`, `:post`, `:put`, `:patch`, `:delete`, `:head`, `:options`.
- O caminho é relativo à `base_url`. Um caminho que leve a outro esquema, host ou porta, ou
  que tenha um segmento `.` ou `..`, levanta `Drasil::Error` antes de qualquer envio. O mesmo
  vale para um id `..` em `find`, `destroy` ou numa associação.
- **Não interpole valores no caminho** (`"loans/#{id}/suspend"`): o valor entra sem
  codificação. Use `Spyke::Path.new("loans/:id/suspend", id: id)`, que codifica, ou
  `ERB::Util.url_encode(id)`.

## Uploads

Um atributo que responde a `content_type` e `path` (um upload do Rails, por exemplo) é enviado
como `multipart/form-data`. Também dá para montar a parte à mão:

```ruby
file = Faraday::Multipart::FilePart.new(io, "application/pdf", "contrato.pdf")
Library::Document.request(:post, "documents", file: file, kind: "contract")
```

- O `content_type` de um upload e o nome do campo vão para o cabeçalho da parte. Com quebra de
  linha (ou aspas, no nome do campo), o Drasil levanta `Drasil::Error` e não envia. Ainda
  assim, prefira o tipo detectado no arquivo ao tipo declarado por quem enviou, e não use o
  nome original do arquivo sem limpar.
- Um cliente com `"Content-Type" => "application/json"` fixo nos headers transforma o upload
  em JSON. Não fixe `Content-Type` no cliente: o Drasil escolhe por requisição.

## Instrumentação

Toda requisição publica `request.drasil` no `ActiveSupport::Notifications`:

```ruby
ActiveSupport::Notifications.subscribe("request.drasil") do |event|
  Rails.logger.info(
    client: event.payload[:client],       # o `name:` do cliente
    resource: event.payload[:resource],   # nome da classe
    method: event.payload[:method],
    path: event.payload[:path],           # sem query string
    url: event.payload[:url].to_s,        # sem query string
    status: event.payload[:status],       # também preenchido quando a requisição falha
    duration_ms: event.duration.round,
    error: event.payload[:exception]&.first
  )
end
```

O payload nunca leva headers, corpo nem query string. O evento `request.spyke`, do Spyke,
continua sendo publicado.

## Várias APIs e várias versões

```ruby
BILLING = Drasil::Client.new(name: :billing, base_url: billing_url, headers: billing_headers, default_parser: Billing::Parser)
CRM     = Drasil::Client.new(name: :crm,     base_url: crm_url,     headers: crm_headers,     default_parser: Crm::Parser)

class Billing::Base < Drasil::Base; self.drasil_client = BILLING; end
class Crm::Base < Drasil::Base;     self.drasil_client = CRM;     end

# outra versão da mesma API: outra base_url, outro cliente
class Crm::V5::Contact < Crm::Base
  self.drasil_client = CRM_V5
  uri "contacts/(:id)"
end
```

Cada cliente tem conexão, headers, timeouts e tabela de parsers próprios. Requisições de
threads diferentes, no mesmo cliente ou em clientes diferentes, não interferem entre si.

## Segurança

Resumo do que a gem garante e do que fica com a aplicação.

A gem garante:

- a requisição nunca sai do esquema, host e porta da `base_url`, nem sobe de nível com `..`;
- uma operação num registro sem id não vira uma operação na coleção;
- credencial não aparece em mensagem de erro, `inspect`, `to_json` nem na instrumentação;
- query string não aparece em mensagem de erro nem na instrumentação;
- a resposta da API é tratada como dado: o JSON é decodificado pela biblioteca padrão, sem
  criar objetos, com limite de profundidade, e uma chave da resposta não troca o cliente da
  classe;
- header e parte de upload com quebra de linha são recusados.

Fica com a aplicação:

- declarar a gem com `git:` e `tag:`;
- guardar a credencial fora do código (variável de ambiente ou cofre) e usar `https`;
- passar só chaves permitidas a `create`/`update`/`new`;
- codificar valores interpolados em caminhos de ações customizadas;
- pôr prazo total onde `timeout` por leitura não basta, e teto em laços de paginação;
- lembrar que o corpo da resposta de erro fica em `e.response[:body]`.

O CI roda RuboCop (cops de lint e de segurança) e `bundle-audit` contra o `Gemfile.lock`; o
Dependabot abre PRs de atualização.

## Gerador

Para começar uma gem cliente (cliente, classe-base, parser padrão, um resource de exemplo e
specs):

```bash
bundle exec rake drasil:install
```

Em Rails a task é carregada sozinha; fora dele, ponha `require "drasil/tasks"` no `Rakefile`.
O gerador pergunta o namespace (`my_gem`) e nunca sobrescreve um arquivo existente. Veja o
resultado pronto em [`examples/library_api_client`](examples/library_api_client).

## Uso legado (v1.x)

`Drasil.configure` continua funcionando, com aviso de descontinuação, e sai na 3.0.0:

```ruby
Drasil.configure do |config|
  config.base_url = "https://api.example.com"
  config.headers = { "Authorization" => "Bearer token" }
  config.timeout = 20
  config.open_timeout = 5
  config.add_parser "authors/:id", AuthorParser
end
```

Classes sem `drasil_client` usam essa conexão global. Para migrar:

1. Troque o bloco por um `Drasil::Client.new(...)` guardado numa constante.
2. Crie uma classe-base com `self.drasil_client = CLIENTE` e faça os resources herdarem dela.
3. `Model.find`, `Model.where` e o resto ficam como estão.

Leia as mudanças de comportamento no [CHANGELOG](CHANGELOG.md) antes de atualizar.

## Testes

```bash
bundle exec rake                  # testes + lint (padrão)
bundle exec rake ci               # tudo o que o CI roda
bundle exec rake spec             # só os testes
bundle exec rake spec:example     # suíte do exemplo contra este checkout
bundle exec rake rubocop          # lint e segurança
bundle exec rake bundle:audit     # avisos de segurança das dependências

# Com o Faraday mais antigo que o gemspec aceita:
BUNDLE_GEMFILE=gemfiles/faraday_min.gemfile bundle install
BUNDLE_GEMFILE=gemfiles/faraday_min.gemfile bundle exec rake spec
```

O CI roda essas mesmas tarefas: lint, avisos de dependências, testes em Ruby 3.3 e 3.4, testes
com o Faraday mínimo e a montagem do pacote.

Nos testes da sua integração, use WebMock e a classe-base real; `Drasil::Config.reset!` limpa
a configuração global legada entre exemplos.
