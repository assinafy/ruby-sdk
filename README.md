# SDK Ruby da Assinafy

*Português · [Read in English](README.en.md)*

[![CI](https://github.com/assinafy/ruby-sdk/actions/workflows/ci.yml/badge.svg)](https://github.com/assinafy/ruby-sdk/actions/workflows/ci.yml)
[![Gem Version](https://img.shields.io/gem/v/assinafy.svg)](https://rubygems.org/gems/assinafy)

SDK Ruby 3.2+ (prefira 4.1.0, 4.0.10, 3.4.13 ou 3.3.14) para as operações de integração da [API Assinafy v1](https://api.assinafy.com.br/v1/docs).
O SDK é para servidores: nunca coloque chave de API, segredo OAuth ou código de signatário em aplicativo móvel,
navegador, log ou repositório. A referência completa, com payloads de cada operação, está em
[docs/API_REFERENCE.md](docs/API_REFERENCE.md); o passo a passo e as chamadas de cada recurso estão em
[docs/GUIDE.md](docs/GUIDE.md).

## Instalação e cliente

```ruby
# Gemfile
gem 'assinafy'
```

```ruby
require 'assinafy'

client = Assinafy::Client.new(
  api_key:    ENV.fetch('ASSINAFY_API_KEY'),
  account_id: ENV.fetch('ASSINAFY_ACCOUNT_ID'),
  base_url:   ENV.fetch('ASSINAFY_BASE_URL', 'https://api.assinafy.com.br/v1'),
  timeout:    60
)
```

O SDK exige URL absoluta, usa TLS 1.2+ e aceita
credenciais por cliente: `api_key:` para a workspace ou `token:` para um access token OAuth; se ambas forem
configuradas, a chave não vazia tem precedência. Login, senhas, dois fatores e chaves de API ficam no aplicativo
Assinafy; o SDK não os encapsula. Endpoints públicos e de
signatário removem essas credenciais e enviam apenas o código próprio da operação. Mantenha `timeout` acima de
30 segundos: a renderização de páginas assinadas pode aguardar 30 segundos antes de responder.

## OAuth 2.1 para marketplace

O fluxo é authorization code com PKCE `S256`. Registre um callback HTTPS e, para cada tentativa, guarde o
`code_verifier`, `state` e emissor esperado no servidor.

```ruby
verifier = Assinafy::OAuth.generate_code_verifier
state    = Assinafy::OAuth.generate_state
session.merge!(verifier: verifier, state: state, issuer: Assinafy::OAuth::AUTHORIZATION_SERVER)

url = Assinafy::OAuth.authorization_url(
  client_id:     ENV.fetch('ASSINAFY_CLIENT_ID'),
  redirect_uri:  'https://app.example.com/oauth/callback',
  code_verifier: verifier,
  state:         state,
  scope:         %w[openid profile email documents:read documents:write offline_access]
)
```

No callback, valide `state` e `iss` antes de ler `code` ou `error`; o emissor padrão é
`https://auth.assinafy.com.br`. Troque o código uma única vez, em até 60 segundos:

```ruby
state, issuer = session.delete(:state), session.delete(:issuer)
raise 'Callback inválido' unless state && issuer && params[:state] == state && params[:iss] == issuer
raise 'Autorização recusada' if params[:error]

tokens = Assinafy::Client.new.oauth.exchange_code(
  code:          params.fetch(:code),
  client_id:     ENV.fetch('ASSINAFY_CLIENT_ID'),
  code_verifier: session.delete(:verifier),
  redirect_uri:  'https://app.example.com/oauth/callback'
)

access_token = tokens.fetch('access_token')
workspace_id = Assinafy::Client.new(token: access_token).accounts.list.fetch(:data).first.fetch('id')
oauth_client = Assinafy::Client.new(token: access_token, account_id: workspace_id)
```

Persista workspace, escopos, expiração e tokens criptografados. `offline_access` solicita o refresh token, mas não
aparece no `scope` devolvido. Renove sob um lock por conexão e salve atomicamente o novo access token e o novo
refresh token; cada refresh aposenta o anterior. Nunca repita token/revoke por middleware. Ao desconectar, revogue
o refresh token mais recente. `oauth_client.oauth.userinfo`, `protected_resource_metadata` e
`authorization_server_metadata` completam o fluxo.

## Fluxo completo de assinatura

1. Faça upload de PDF, DOC, DOCX ou ODT (até 25 MB) e espere os metadados.
2. Crie ou reutilize os signatários.
3. Estime o custo.
4. Crie um assignment `virtual` ou `collect`.
5. Se houver aprovadores, aguarde a aprovação de todos. Cada signatário aceita os termos, confirma sua identidade e assina ou recusa.
6. Acompanhe atividades/webhooks, baixe o artefato e verifique seu hash.
7. Opcionalmente registre termos contratuais, aditivos, renovação ou encerramento.
8. Cancele (`documents.cancel`) ou exclua somente os recursos que sua aplicação possui, depois dos dependentes.

```ruby
document = client.documents.upload(file_path: '/tmp/contract.pdf')
document = client.documents.wait_until_ready(document.fetch('id'))

signer = client.signers.find_by_email('signer@example.com') ||
         client.signers.create(full_name: 'Example Signer', email: 'signer@example.com')

request = {
  method: 'virtual',
  signers: [{
    signer_id: signer.fetch('id'),
    verification_method: 'Email',
    notification_methods: ['Email']
  }],
  expires_at: (Time.now + 86_400).iso8601
}

cost       = client.assignments.estimate_cost(document.fetch('id'), request)
raise 'Saldo insuficiente' unless cost.fetch('has_sufficient_resources')
request[:max_total_credits] = cost.fetch('total_credits')
key = ENV.fetch('ASSINAFY_ASSIGNMENT_KEY') # Guarde uma chave única por envio.
assignment = client.assignments.create(document.fetch('id'), request, idempotency_key: key)
```

Se perder a resposta, repita apenas `assignments.create` com o mesmo documento e a mesma chave.
O servidor devolve a solicitação existente sem cobrar ou convidar novamente. Com OAuth, peça
`documents:read` e `documents:write`. Em caso de `409 IdempotencyKeyInUse`, aguarde antes de repetir.
Uploads e a criação de signatários, tags, campos, equipes e contas também aceitam `idempotency_key:`.

`Client#upload_and_request_signatures` executa upload, signatários e assignment numa chamada e valida todo o
pedido, incluindo os métodos de cada signatário, antes da rede. Templates configurados usam `client.documents.create_from_template`; aguarde o estado
`pending_signature` para ler o assignment gerado. Use uma chave própria para cada geração por template.

Para restringir o acesso desde o envio, use `client.documents.upload('contrato.pdf', team_id: equipe_id)`.
A mesma opção vale para `upload_and_request_signatures`. Com `templates:write`, use
`client.templates.set_team(template_id, equipe_id)` para que novos documentos herdem a equipe do template.
Os documentos já enviados mantêm a equipe anterior. Um proprietário pode passar `nil` para liberar o template
para todo o espaço de trabalho. Consulte [equipes e permissões](docs/GUIDE.md#teams-and-visibility)
para os escopos OAuth `teams:read` e `teams:write`, a identidade da conta e o acesso de cada integração.
Na limpeza de um upload, `documents.delete(id, unassigned_only: true)` preserva documentos com assignment.

Para vários documentos na mesma solicitação, use `client.envelopes.estimate_cost` e `create` com `name`,
`signers` e `documents: [{ id: 'document-id', signer_ids: ['signer-id'] }]`. Cada documento mantém sua assinatura
e artefatos; a criação aceita `idempotency_key:` e `max_total_credits` limita o gasto. A mesma proteção de custo
existe em assignments e templates. Consulte uso e recursos do plano em `accounts.usage` e `accounts.get`.

`assignments.schedule` e `envelopes.schedule` exigem plano pago ativo ou contrato e recebem `send_at:` (de uma hora a 90 dias); acompanhe, cancele ou
antecipe com `scheduled_sends`. Também há `documents.signer_capacities`, `watchers`/`set_watchers`,
`notification_history` e `documents.cancel`, que interrompe a assinatura e mantém o documento. Veja o
[guia de integração](docs/GUIDE.md#scheduled-sends-and-document-recipients).

`reminder: 'daily'` ou `'weekly'` está disponível em planos pagos e agenda até cinco lembretes automáticos por signatário Email. O signatário pode
interrompê-los com `signers.stop_reminders(signer_access_code:)`; lembretes manuais e o aviso de prazo continuam.

Em planos pagos, `hide_signers: true` oculta os signatários uns dos outros em assignments, envelopes e templates,
e `hide_signer_count: true` oculta também a quantidade. Não use com `DigitalCertificate`. Veja
[signatários ocultos](docs/GUIDE.md#hidden-signers).

### Aprovação e troca de destinatário

Em planos pagos, inclua `approvers: [{ id: 'approver-id', verification_method: 'Email' }]` no pedido antes
da estimativa. Use contatos distintos dos signatários. Após a verificação, consulte
`client.signers.workflow(signer_access_code: codigo)`. Um aprovador usa `signers.approve` ou
`assignments.decline`. Uma recusa interrompe o fluxo.

Para permitir uma transferência pelo signatário, defina `allow_handoff: true` no assignment ou envelope.
Consulte o escopo em `workflow` antes de chamar `signers.handoff`. Para trocar o destinatário como remetente,
consulte `assignments.replacement_preview` e confirme com `assignments.replace_signer`.
Veja os [pedidos e as respostas](docs/GUIDE.md#approvals-and-recipient-changes).

### Verificação e notificação

| `verification_method` | Notificação | Regras |
| --- | --- | --- |
| `Email` | `Email` | código por e-mail |
| `Whatsapp` | `Whatsapp` | código por WhatsApp; 0,4 crédito no Pro e 0,45 nos demais planos |
| `IdDocumentFaceMatchBasic` | `Email` ou `Whatsapp` | documento + selfie; requer CPF válido e recurso na conta; 0,25 a 1,5 crédito conforme o plano |
| `DigitalCertificate` | `Email` ou `Whatsapp` | A1/A3 no Web PKI hospedado; somente assignment `virtual`; preço do plano |

Os preços dependem do plano; `estimate_cost` devolve o valor exato com o detalhamento. Use exatamente uma
notificação por signatário. Etapas são opcionais, mas, quando usadas, devem ser positivas,
contíguas a partir de 1 e atribuídas a todos; valores iguais são paralelos. Um signatário de certificado fica
sozinho na etapa. Em `collect`, os campos identificam os signatários. Liste-os para configurar métodos ou etapas.
O prazo deve ficar pelo menos uma hora no futuro. Sem fuso, vale UTC. Uma data sem hora vence às 23h59 UTC.
Na criação de assignments e documentos por template e em `reset_expiration`, o prazo também aceita
segundos Unix em número inteiro ou texto. Para remover o prazo, passe `nil` explicitamente ao redefini-lo.

Use `sign_as` para indicar em que qualidade a pessoa assina um documento, template ou envelope.
Em um assignment, o mesmo contato pode assinar [em duas qualidades](docs/GUIDE.md#two-signing-capacities)
com uma única assinatura. Repita o ID exato com dois valores diferentes de `sign_as` e os mesmos métodos,
etapa e opção de assinatura embutida. Em `collect`, associe ao menos um campo a cada qualidade.

Na biometria, `signers.start_identity_verification(consent: true, signer_access_code:)` devolve uma URL bearer:
preserve o fragmento e não a armazene em logs ou browser storage. O revisor usa `assignments.identity_review`,
`identity_review_image` e `decide_identity_review`. Evidências existem apenas durante `InReview` e não devem ser
cacheadas; imagens e decisões exigem chave de API. OAuth pode ler o resumo com `documents:read`. Uma rejeição
cancela o documento. Certificados A1/A3 são concluídos no fluxo hospedado; o SDK não
inventa os endpoints de handshake ainda não publicados.

Antes da verificação, `client.signers.set_language('en', signer_access_code: codigo)` define o idioma
da página e das mensagens deste signatário para os próximos pedidos na mesma conta. Também aceita `pt-BR`.

Operações do signatário usam `signer_access_code:` sem chave/token da workspace. O fluxo inclui termos,
confirmação de dados, OTP, identidade, imagem de assinatura, `assignments.sign`/`decline` e operações em lote em
`signer_documents`. Para `virtual`, envie `[]` a `assignments.sign`; para `collect`, grave imagens PNG ou JPEG de
assinatura e rubrica. Envie `true` ou `false` para `checkbox`, o texto exato para `choice` e um número ou texto
para `number`. Campos opcionais podem ficar sem valor. Veja [campos e opções](docs/GUIDE.md#fields).
O mesmo código autentica `documents.details`, o download original, thumbnails e páginas;
expansões e artefatos renderizados com assinaturas continuam restritos à workspace.

Para exigir uma imagem de assinatura em um documento `virtual`, use `require_signature_image: true` na criação
ou no agendamento de assignments e envelopes, na geração por template ou em `upload_and_request_signatures`.
Uma imagem já armazenada serve. Se faltar, `sign` e `sign_multiple` devolvem `400 SignatureMissing`.
Use `signers.upload_signature` com PNG ou JPEG antes de assinar. Certificados digitais dispensam a imagem.

Para exigir a rolagem até o fim, envie `require_scroll_to_end: true` na criação ou no agendamento do assignment.
Consulte `assignments.signer_document(signer_access_code: codigo, expand: 'require_scroll_to_end')`.
Só passe `scrolled_to_end: true` a `sign` ou `sign_multiple` após o signatário chegar ao fim de cada documento.
O certificado registra essa declaração. Veja o [fluxo de confirmação](docs/GUIDE.md#scroll-confirmation).

Assinatura embutida usa `embedded: true` em signatários Email/Whatsapp, origens cadastradas em `accounts` e
`assignments.create_embed_session` no servidor. Exige recurso Embed e chave de API, sem OAuth de terceiros.
Para obter a cópia certificada com o token do link recebido, use
`client.signer_documents.download_certified_copy(token)`. Acrescente `pades: true` para o PDF com assinatura
qualificada quando disponível.

Use `SignerEmailFailed` em `users.update_notification_preferences` ou na política da conta para receber
avisos de falha na entrega de convites por e-mail. Consulte o resultado em `documents.notification_history`.

## Webhooks e artefatos

Cadastre o endpoint uma vez e guarde o segredo `whsec_...` em local seguro.

```ruby
endpoint = client.webhooks.create_endpoint(
  url: 'https://example.com/webhooks/assinafy',
  email: 'ops@example.com',
  events: ['document_ready'],
  signing_enabled: true
)

secret = endpoint.fetch('secret')
```

A cada entrega, recupere o segredo e verifique o corpo bruto antes de interpretar o JSON.

```ruby
verifier = Assinafy::Support::WebhookVerifier.new(secret)
raise 'invalid webhook' unless verifier.verify_delivery(raw_body, request.headers)

event = verifier.extract_event(raw_body)
```

Elimine duplicatas por `webhook-id`. O timestamp tem tolerância padrão de 300 segundos. Aplicações OAuth precisam guardar
o segredo da criação: a leitura exige chave de API; OAuth com `webhooks:write` pode rotacionar e guardar o novo
segredo. `keep_previous: true` mantém ambos por 24 horas. Depois da certificação, use
`documents.download`, `thumbnail`, `download_page`, `activities` e `verify` conforme o artefato.

Ao receber `document_ready`, consulte o documento e baixe o PDF certificado. Para verificar o documento,
use o código impresso no certificado ou o hash fornecido pela Assinafy.

```ruby
id = document.fetch('id')
if client.documents.details(id).fetch('status') == 'certificated'
  pdf = client.documents.download(id, 'certificated')
  valid = client.documents.verify(ENV.fetch('ASSINAFY_SIGNATURE_HASH')).fetch('is_valid')
end
```

## Contratos, erros e recursos

Planos com contract tracking usam `client.contracts` para termos, família, aditivo, renovação e encerramento.
Envie o `updated_at` lido como precondição de escrita; conflito concorrente responde `409`. Uma renovação repetível
usa o `term` atual ou `end_date` posterior.

Proprietários podem consultar `client.accounts.hidden_documents` e restaurar um documento antes da
eliminação definitiva com `client.accounts.restore_hidden_document(id)`. Desativar a retenção não recupera
documentos já ocultos. Veja [retenção e prazos](docs/GUIDE.md#document-retention).

Falhas da API levantam `Assinafy::ApiError`; OAuth usa `OAuthError < ApiError`; entrada inválida usa
`ValidationError`; transporte/TLS usa `NetworkError`. `ApiError#rate_limit` expõe limite/restante/reset e
`#retry_after` o atraso de `429`; o SDK nunca repete automaticamente. Listagens paginadas devolvem
`{ data:, meta: }`, listas simples devolvem `Array`, binários devolvem `String` e respostas vazias devolvem `nil`.

Recursos: `accounts`, `teams`, `oauth`, `users`, `documents`, `contracts`, `signers`, `signer_documents`,
`assignments`, `envelopes`, `scheduled_sends`, `templates`, `tags`, `fields`, `webhooks` e `webhook_verifier`. As assinaturas RBS ficam em
[`sig/assinafy.rbs`](sig/assinafy.rbs).

## Desenvolvimento

```bash
bundle exec rspec
bundle exec rubocop --cache false
bundle exec bundler-audit check --update
rbs -I sig validate
ruby scripts/check_api_contract.rb
```

Licença: [MIT](LICENSE).
