# Assinafy Ruby SDK

*[Leia em português](README.md) · English*

[![CI](https://github.com/assinafy/ruby-sdk/actions/workflows/ci.yml/badge.svg)](https://github.com/assinafy/ruby-sdk/actions/workflows/ci.yml)
[![Gem Version](https://img.shields.io/gem/v/assinafy.svg)](https://rubygems.org/gems/assinafy)

Ruby 3.2+ SDK (prefer 4.1.0, 4.0.10, 3.4.13 or 3.3.14) for the integration operations of the
[Assinafy API v1](https://api.assinafy.com.br/v1/docs): OAuth 2.1, documents, envelopes, contracts, signers,
assignments with every verification and notification method, embedded signing, scheduled sends, templates,
tags, fields and signed webhooks.

Run it on your server. Keep API keys, OAuth client secrets, refresh tokens and signer access codes out of mobile
and browser bundles, logs and repositories.

[Integration guide](docs/GUIDE.md) · [API requests and responses](docs/API_REFERENCE.md) · [Ruby types](sig/assinafy.rbs)

## Installation

```ruby
gem 'assinafy'
```

From GitHub Packages, with a token that has `read:packages`:

```ruby
source 'https://rubygems.pkg.github.com/assinafy' do
  gem 'assinafy'
end
```

## Configuration and authentication

```ruby
require 'assinafy'

client = Assinafy::Client.new(
  api_key:        ENV.fetch('ASSINAFY_API_KEY'),       # or token: for an OAuth access token
  account_id:     ENV.fetch('ASSINAFY_ACCOUNT_ID'),    # default workspace; methods accept an override
  base_url:       'https://api.assinafy.com.br/v1',    # default
  webhook_secret: ENV['ASSINAFY_WEBHOOK_SECRET'],
  timeout:        60
)
```

| Credential | Who acts | Use for |
| --- | --- | --- |
| `api_key:` (`X-Api-Key`) | the workspace | back-end integrations; generate the key in the Assinafy app |
| `token:` from OAuth 2.1 | an app on behalf of a user | marketplace apps; register the OAuth client in the Assinafy app |

User login, passwords, two-factor setup and API-key management stay in the Assinafy app; the SDK does not wrap
them.

Configure one credential per client; when both are set only `X-Api-Key` is sent. Public and signer endpoints,
OAuth token and revocation requests, and discovery documents strip workspace credentials automatically. `base_url` must be an absolute `http(s)` URL, connections
require TLS 1.2+, and every request sends `User-Agent: Assinafy-Ruby-SDK/v<version>`. Keep `timeout` above 30
seconds: signed page renders can wait 30 seconds before answering.

## OAuth 2.1 for marketplace apps

Authorization code with mandatory PKCE `S256`. Register an HTTPS callback in the Assinafy app, then for each
attempt store the verifier, the state and the expected issuer on your server:

```ruby
verifier = Assinafy::OAuth.generate_code_verifier
state    = Assinafy::OAuth.generate_state
session.merge!(code_verifier: verifier, state: state, issuer: Assinafy::OAuth::AUTHORIZATION_SERVER)

redirect_to Assinafy::OAuth.authorization_url(
  client_id:     ENV.fetch('ASSINAFY_CLIENT_ID'),
  redirect_uri:  'https://app.example.com/oauth/callback',
  code_verifier: verifier,
  state:         state,
  scope:         %w[openid profile email documents:read documents:write offline_access]
)
```

On the callback, compare `state` and `iss` with the stored values before reading `code` or `error`, then exchange
the single-use code at once (it expires 60 seconds after consent) and never retry it:

```ruby
state, issuer = session.delete(:state), session.delete(:issuer)
raise 'Invalid callback' unless state && issuer && params[:state] == state && params[:iss] == issuer
raise 'Authorization declined' if params[:error]

tokens = Assinafy::Client.new.oauth.exchange_code(
  code:          params.fetch(:code),
  client_id:     ENV.fetch('ASSINAFY_CLIENT_ID'),
  code_verifier: session.delete(:code_verifier),
  redirect_uri:  'https://app.example.com/oauth/callback'
)
access_token = tokens.fetch('access_token')
workspace = Assinafy::Client.new(token: access_token).accounts.list.fetch(:data).first
user_client = Assinafy::Client.new(token: access_token, account_id: workspace.fetch('id'))
```

Persist the workspace, granted scopes, expiry and encrypted tokens. Each refresh returns a new refresh token valid
for 30 days and retires the old one, so refresh one at a time per connection, inside a lock, and store both new
tokens atomically. The SDK sends token and revoke requests exactly once; never add retry middleware. On
disconnect, revoke the latest refresh token:

```ruby
connection.with_lock do
  next if connection.expires_at > Time.now + 60
  tokens = Assinafy::Client.new.oauth.refresh(refresh_token: connection.refresh_token,
                                              client_id: ENV.fetch('ASSINAFY_CLIENT_ID'))
  connection.update!(access_token: tokens.fetch('access_token'), refresh_token: tokens.fetch('refresh_token'),
                     expires_at: Time.now + tokens.fetch('expires_in'))
end

Assinafy::Client.new.oauth.revoke(token: connection.refresh_token, client_id: ENV.fetch('ASSINAFY_CLIENT_ID'),
                                  token_type_hint: 'refresh_token')
```

`offline_access` grants the refresh token but never appears in the returned `scope`. `oauth.userinfo`,
`protected_resource_metadata` and `authorization_server_metadata` complete the flow; a `403` names the missing
scope in `error.context[:www_authenticate]`. OAuth failures raise `Assinafy::OAuthError` with `error` and
`error_description`. See the [guide](docs/GUIDE.md#oauth-21) for scopes, failure handling and token exchange.

## Complete signing flow

1. Upload a PDF, DOC, DOCX or ODT (up to 25 MB) and wait for its metadata, or pick a configured template.
2. Create or reuse signers; store `government_id` for certificate or biometric verification.
3. Estimate the cost, then create a `virtual` or `collect` assignment, an envelope or a scheduled send.
4. Wait for any required approvals. The signer accepts the terms, verifies their identity, and signs or declines.
5. Follow webhooks or activities, download the signed artifact and verify it.
6. Track contract terms when the plan includes them; cancel or delete only what your app owns.

```ruby
document = client.documents.upload({ file_path: './contract.pdf' })
document = client.documents.wait_until_ready(document.fetch('id'))

signer = client.signers.find_by_email('signer@example.com') ||
         client.signers.create(full_name: 'Example Signer', email: 'signer@example.com')

request = {
  method:            'virtual',
  signers:           [{ id: signer.fetch('id'), verification_method: 'Email', notification_methods: ['Email'] }],
  message:           'Please review and sign.',
  expires_at:        (Time.now + 7 * 86_400).utc.iso8601
}

cost = client.assignments.estimate_cost(document.fetch('id'), request)
raise 'Insufficient resources' unless cost.fetch('has_sufficient_resources')
request[:max_total_credits] = cost.fetch('total_credits')
key = ENV.fetch('ASSINAFY_ASSIGNMENT_KEY') # Persist one key per intended send.
assignment = client.assignments.create(document.fetch('id'), request, idempotency_key: key)
assignment['signing_urls'] # => [{ 'signer_id' => '...', 'url' => 'https://app.assinafy.com.br/sign/...' }]
```

After a lost response, repeat only `assignments.create` with the same document and key. OAuth replay requires
`documents:read` and `documents:write`. On `409 IdempotencyKeyInUse`, wait before reusing the key. Uploads and the
creation of signers, tags, fields, teams and accounts also accept `idempotency_key:`.

`client.upload_and_request_signatures(source:, signers:, ...)` runs upload, signer creation and the assignment
in one call; it validates the whole request, including each signer's methods, before uploading anything, and
leaves `document` and `signer_ids` in `error.context` if a later step fails.

To restrict visibility from upload, use `client.documents.upload('contract.pdf', team_id: team_id)`.
The workflow helper also accepts `team_id:`. With `templates:write`, call
`client.templates.set_team(template_id, team_id)` to assign future sends to that team. Existing documents
keep their team. An owner can pass `nil` to restore workspace visibility for the template.
See [teams and visibility](docs/GUIDE.md#teams-and-visibility) for the
`teams:read` and `teams:write` scopes, account identity and per-integration access.

### Approvals and recipient changes

On paid plans, add `approvers: [{ id: 'approver-id', verification_method: 'Email' }]` to the assignment
before estimating. After verification, read `client.signers.workflow(signer_access_code: code)`. An approver
uses `signers.approve` or `assignments.decline`. Signing starts when all approve. A rejection stops the request.

Set `allow_handoff: true` on an assignment or envelope to let a verified signer transfer pending documents
once with `signers.handoff`. Senders use `assignments.replacement_preview` before `assignments.replace_signer`.
See [approval and transfer requests](docs/GUIDE.md#approvals-and-recipient-changes).

### Verification and notification methods

| `verification_method` | Notification | Requirements | Cost per signer |
| --- | --- | --- | --- |
| `Email` (default) | `Email` | email | 0 |
| `Whatsapp` | `Whatsapp` | `whatsapp_phone_number`, paid plan | WhatsApp notification (0.4 on Pro, 0.45 otherwise) |
| `DigitalCertificate` | `Email` or `Whatsapp` | CPF/CNPJ in `government_id`, `virtual` only, alone in its step | plan price + notification |
| `IdDocumentFaceMatchBasic` | `Email` or `Whatsapp` | valid CPF, account feature | 0.25 to 1.5 by plan + notification |

Prices depend on the plan; `estimate_cost` returns the exact charge with its breakdown. Send exactly one
notification method per signer. Steps are all-or-none, positive and contiguous from 1; equal
steps sign in parallel. Collect assignments infer signers from fields. List signers to customize their methods
or steps. Deadlines must be at least one hour ahead. Missing offsets mean UTC and dates alone mean 23:59 UTC.
Assignments, template generation and deadline resets accept Unix seconds as integers or numeric strings.
Pass `nil` to `reset_expiration` to remove a deadline. `sign_as` records a signing
capacity (`AssignmentResource::SIGNER_CAPACITIES`). The SDK validates the method, notification channel,
steps and capacity locally. Set a capacity per envelope signer or template signing role.
On an assignment, one contact can [sign in two capacities](docs/GUIDE.md#two-signing-capacities) with
one invitation and charge. Repeat the exact ID with two different explicit capacities and matching settings.

Set `require_signature_image: true` on an assignment, envelope, scheduled send, template document or the upload
helper to require a stored signature for virtual signing. See [signature images](docs/GUIDE.md#signature-images)
for `400 SignatureMissing` and the certificate exception. On paid plans the same calls accept `hide_signers` and
`hide_signer_count` to [hide signers from each other](docs/GUIDE.md#hidden-signers).

Set `require_scroll_to_end: true` when creating or scheduling an assignment to require
[scroll confirmation](docs/GUIDE.md#scroll-confirmation). Read it with `assignments.signer_document`
and `expand: 'require_scroll_to_end'`. Pass `scrolled_to_end: true` to `sign` or `sign_multiple` only after
the signer reaches the end of every document covered by the declaration.

- **Biometric:** the signer consents with `signers.start_identity_verification(consent: true,
  signer_access_code:)` and opens the returned capture URL unchanged (it is a bearer link). An account reviewer
  uses `assignments.identity_review`, `identity_review_image` and `decide_identity_review`; a rejection cancels
  the document.
- **A1/A3 certificate:** the signer completes the hosted Web PKI flow from `signing_urls`; the `pades` artifact
  carries the qualified signature. With a completion link token, use
  `client.signer_documents.download_certified_copy(token, pades: true)` to download it.
- **Language** — `client.signers.set_language('en', signer_access_code: code)` sets the signing page and
  messages for this and later requests in the workspace. The signer may choose `en` or `pt-BR` before verification.
- **Signer side:** calls take `signer_access_code:` and never send workspace credentials. Virtual assignments
  sign with `assignments.sign(document_id, assignment_id, [], signer_access_code:)`; collect assignments first
  store signature and initial images (PNG or JPEG) and send the field values. Use booleans for checkboxes,
  exact option text for choices, and numbers or strings for numeric fields. Optional values can be omitted.
  See [Fields](docs/GUIDE.md#fields). The same code authenticates
  `documents.details`, original downloads, thumbnails and pages; expansions and signed renders remain workspace-only.

### Templates, envelopes and scheduled sends

```ruby
client.documents.create_from_template('template-id', [{ role_id: 'role-id', id: signer.fetch('id') }],
                                      { name: 'Contract', idempotency_key: 'request-id' })

envelope = client.envelopes.create(
  { name: 'Agreement and annex', signers: [{ id: signer.fetch('id') }],
    documents: [{ id: 'document-1', signer_ids: [signer.fetch('id')] },
                { id: 'document-2', signer_ids: [signer.fetch('id')] }] },
  idempotency_key: 'request-id'
)

scheduled = client.assignments.schedule(unassigned_document_id, request, send_at: (Time.now + 7200).utc.iso8601)
client.scheduled_sends.list                    # also cancel(id) and send_now(id)
```

A template document starts `uploaded` with `assignment: nil`; follow it until `pending_signature`. Envelopes group
up to 20 documents and 20 signers, and `envelopes.schedule` schedules one. Scheduling requires an active paid plan or contract.
Scheduling sends nothing and charges nothing until delivery, one hour to 90 days ahead. Scheduled sends take no
idempotency key. Reuse the same key after a lost template or envelope creation response.
`max_total_credits` refuses a creation above the approved cost with `409 CreditCeilingExceeded`.

On paid plans, `reminder: 'daily'` or `'weekly'` schedules at most five automatic reminders per Email signer.
A signer stops them with `client.signers.stop_reminders(signer_access_code:)`; manual reminders and the deadline notice continue.

Enable `SignerEmailFailed` in email preferences and workspace policy for failed invitation alerts.
`documents.set_watchers` replaces the list of up to ten contacts who receive the final status, `documents.signer_capacities` reads
`sign_as`, and `documents.notification_history` reports delivery and opens.

### Embedded signing

With the Embed feature and an API key, register exact origins with
`accounts.create_embed_origin('https://app.example.com')`, create Email/Whatsapp signers with `embedded: true`,
then mint a five-minute, single-use URL from your backend each time the frame is shown:

```ruby
session = client.assignments.create_embed_session(document_id, assignment_id, signer_id)
session['url'] # load in an iframe; confirm the outcome through webhooks or a document read
```

### Webhooks

```ruby
endpoint = client.webhooks.create_endpoint(
  url: 'https://app.example.com/webhooks/assinafy', email: 'ops@example.com',
  events: %w[document_ready signer_signed_document signer_rejected_document], signing_enabled: true
)
secret = endpoint.fetch('secret')
```

Store the secret securely. For each delivery, verify the raw bytes before parsing the event.

```ruby
def verified_event(request, secret)
  verifier = Assinafy::Support::WebhookVerifier.new(secret)
  return unless verifier.verify_delivery(request.raw_post, request.headers)

  verifier.extract_event(request.raw_post)
end
```

Reject a nil result and deduplicate verified deliveries by `webhook-id`. Verification follows Standard Webhooks with
a 300-second tolerance. `rotate_endpoint_secret(id, keep_previous: true)` keeps both secrets signing for 24 hours.
OAuth apps cannot read a secret but can rotate it with `webhooks:write`.

### Progress, artifacts, contracts and cleanup

```ruby
client.documents.signing_progress(document.fetch('id')) # => { signed: 1, total: 2, pending: 1, percentage: 50.0 }
pdf = client.documents.download(document.fetch('id'), 'certificated')
client.documents.verify('signature-hash')['is_valid']

terms = client.contracts.get(document.fetch('id'))      # nil when the document has no contract terms
client.contracts.update(document.fetch('id'), { end_date: '2027-12-31', updated_at: terms&.fetch('updated_at') })

# Separate cleanup cases for documents owned by the application
client.documents.cancel(pending_id) # ends signing and keeps the document
client.documents.delete(upload_id, unassigned_only: true) # 409 if an assignment exists
```

Contract writes need a plan with contract tracking; pass the `updated_at` you read so a concurrent change answers
`409` instead of being overwritten. `cancel` moves a pending document to `rejected_by_user` and notifies its
signers; documents of an open envelope are cancelled through the envelope.

Owners can list hidden documents with `client.accounts.hidden_documents` and restore one before erasure
with `client.accounts.restore_hidden_document(id)`. Disabling retention leaves previously hidden documents
scheduled for erasure. See [document retention](docs/GUIDE.md#document-retention).

## Responses and errors

Methods return the unwrapped `data` of the `{ status, message, data }` envelope. Paginated lists return
`{ data:, meta: }` (`per_page:` becomes `per-page`), simple lists return an `Array`, downloads return a binary
`String`, and empty successes return `nil`. OAuth token and userinfo calls return flat objects. Revocation returns `nil`.

| Error | Raised when |
| --- | --- |
| `Assinafy::ValidationError` | input is invalid; raised before any request |
| `Assinafy::ApiError` | the API refuses; exposes `status_code`, `error_code`, `response_data`, `rate_limit`, `retry_after` |
| `Assinafy::OAuthError` | an OAuth endpoint refuses (subclass of `ApiError`) |
| `Assinafy::NetworkError` | connection, timeout or TLS failure |

Branch on `error_code` (for example `PlanRestricted`, `InsufficientScope`, `ContractChanged`,
`CreditCeilingExceeded`, `FreePlanEmailLimit`), not on the localized message. The SDK never retries; on `429` wait
`retry_after` seconds, except for `FreePlanEmailLimitExceeded`: send to fewer signers.

## Resources

`client.oauth`, `accounts`, `teams`, `users`, `documents`, `envelopes`, `contracts`, `signers`,
`signer_documents`, `assignments`, `scheduled_sends`, `templates`, `tags`, `fields`, `webhooks` and the local
`webhook_verifier`. The [guide](docs/GUIDE.md#resource-reference) lists the calls for each one.

## Development

```bash
bundle exec rspec                         # unit suite with the route coverage matrix
bundle exec rubocop --cache false
bundle exec bundler-audit check --update
rbs -I sig validate                       # rbs installed outside the bundle
ruby scripts/check_api_contract.rb
```

`spec/integration` holds opt-in live tests (`ASSINAFY_LIVE=1` plus credentials). They create and remove real
resources and send real email to the test recipients you configure.

Pull requests and issues are welcome at <https://github.com/assinafy/ruby-sdk>. License: [MIT](LICENSE).
