# Assinafy Ruby SDK integration guide

This guide walks an integration end to end and lists the Ruby call for every resource. The
[README](../README.en.md) has the short version; the [API reference](API_REFERENCE.md) maps every operation to
its Ruby method with exact authentication, parameters, request bodies and responses.

## Requirements

Use Ruby 3.2 or later. Bundler installs Faraday 2.x (at least 2.14.4) and faraday-multipart 1.x
(at least 1.0.4 on Ruby 3, at least 1.2.0 on Ruby 4). If your application locks older versions,
update those gems together.

## Authentication

| Credential | Who acts | Use for |
| --- | --- | --- |
| **API key** (`api_key:`) | the workspace | back-end integrations. Permanent. Sent as `X-Api-Key`; generate it in the Assinafy app. |
| **OAuth 2.1** (`token:`) | an app, **on behalf of** a user | marketplace apps, third-party integrations, AI assistants. See [OAuth 2.1](#oauth-21). |

Configure exactly one credential per client; if both are supplied, the SDK sends only `X-Api-Key`. A client with
no credentials serves OAuth and the public or signer endpoints — the SDK strips `X-Api-Key`/`Authorization` from
those calls regardless. User login, passwords, two-factor setup and API-key management happen in the Assinafy app;
the SDK does not wrap them.

## OAuth 2.1

Use OAuth when an application acts **on behalf of a user**, with that user's permission. Unlike an API key, the
token is scoped to one workspace and carries only the scopes the user approved. Third-party OAuth tokens cannot
reach billing, account lifecycle, credential management, webhook-secret reads, embed-session creation,
biometric review images/decisions, or admin surfaces, whatever scopes they hold.

The flow is authorization-code with **mandatory PKCE**; the authorization server accepts `S256` only.

| Scope | Grants |
| --- | --- |
| `documents:read` | Read documents, pages, tags, signers, assignments, activity, webhook deliveries |
| `documents:write` | Create, update, delete documents and manage their signers and assignments |
| `templates:read` | Read templates, pages, roles, fields, tags |
| `templates:write` | Create, update, delete templates |
| `account:read` | Read the workspace profile, theme, logo, webhook endpoints |
| `webhooks:write` | Create, change, deactivate, and delete the workspace's webhook endpoints |
| `teams:read` | List workspace teams |
| `teams:write` | Manage teams, membership and bulk moves when authorized by an owner |
| `openid` | Identify the user (`sub` claim) and enable `/oauth/userinfo` |
| `profile` | Include the user's name in the claims |
| `email` | Include the user's email and verification status in the claims |
| `offline_access` | Be issued a refresh token (never echoed in the returned `scope`) |

**1. Register a callback and redirect the user.** Register an HTTPS callback URL in the Assinafy application.
For each authorization attempt, store the verifier, the state, and the expected issuer:

```ruby
verifier = Assinafy::OAuth.generate_code_verifier
state    = Assinafy::OAuth.generate_state

session[:assinafy_code_verifier] = verifier
session[:assinafy_state]         = state
session[:assinafy_issuer]        = Assinafy::OAuth::AUTHORIZATION_SERVER # issuer of the server this attempt uses

redirect_to Assinafy::OAuth.authorization_url(
  client_id:     ENV.fetch('ASSINAFY_CLIENT_ID'),
  redirect_uri:  'https://app.example.com/oauth/callback',
  code_verifier: verifier,
  state:         state,
  scope:         %w[documents:read documents:write openid profile email offline_access]
)
```

The `code_challenge` is derived from the verifier; the verifier itself never appears in the URL.
`Assinafy::OAuth::AUTHORIZATION_SERVER` is the default issuer. For a configured authorization server, pass the
`authorization_endpoint:` its discovery metadata publishes and store that server's issuer instead.

**2. Validate the callback and exchange the code.** Check `state` and `iss` against the values stored for this
attempt before anything else, including on an `error=` return — that is the CSRF check, and it rejects responses
that are not yours. The code is single-use and expires 60 seconds after approval: exchange it at once, with the
same `redirect_uri`, and never retry.

```ruby
expected_state  = session.delete(:assinafy_state)
expected_issuer = session.delete(:assinafy_issuer)
unless expected_state.is_a?(String) && !expected_state.empty? &&
       expected_issuer.is_a?(String) && !expected_issuer.empty? &&
       params[:state] == expected_state && params[:iss] == expected_issuer
  raise 'authorization response is not ours'
end
raise "authorization not granted: #{params[:error]}" if params[:error] # access_denied, invalid_scope, ...

tokens = Assinafy::Client.new.oauth.exchange_code(
  code:          params.fetch(:code),
  client_id:     ENV.fetch('ASSINAFY_CLIENT_ID'),
  code_verifier: session.delete(:assinafy_code_verifier),
  redirect_uri:  'https://app.example.com/oauth/callback'
)
# => { 'access_token' => ..., 'token_type' => 'Bearer', 'expires_in' => 3600,
#      'refresh_token' => ..., 'scope' => 'documents:read documents:write openid profile email' }
```

The SDK checks the `code_verifier` grammar locally, because the server reports a malformed verifier as
`invalid_grant` — indistinguishable from an expired code.

**3. Persist the connection and act as the user.** The token works only in the workspace the user picked.

```ruby
access_token = tokens.fetch('access_token')
workspace_id = Assinafy::Client.new(token: access_token).accounts.list[:data].first.fetch('id')

connection = Connection.create!(
  workspace_id:  workspace_id,
  scope:         tokens.fetch('scope'),
  access_token:  access_token,               # store encrypted
  refresh_token: tokens['refresh_token'],    # store encrypted
  expires_at:    Time.now + tokens.fetch('expires_in')
)

user_client = Assinafy::Client.new(token: connection.access_token, account_id: connection.workspace_id)
user_client.documents.list
user_client.oauth.userinfo  # => { 'sub' => ..., 'name' => ..., 'email' => ... } (openid scope)
```

**4. Refresh with rotation, one at a time per connection.** Every refresh returns a **new** refresh token, valid
for another 30 days, and retires the old one, so a connection only expires after 30 days without a refresh.
Reusing a retired refresh token ends the whole connection, so refresh under a per-connection lock and store the
new tokens atomically before using them:

```ruby
connection.with_lock do                          # row lock: one refresh at a time per connection
  next if connection.expires_at > Time.now + 60  # another worker already refreshed

  tokens = Assinafy::Client.new.oauth.refresh(
    refresh_token: connection.refresh_token,
    client_id:     ENV.fetch('ASSINAFY_CLIENT_ID')
  )

  connection.update!(
    refresh_token: tokens.fetch('refresh_token'),
    access_token:  tokens.fetch('access_token'),
    expires_at:    Time.now + tokens.fetch('expires_in')
  )
end
user_client = Assinafy::Client.new(token: connection.access_token, account_id: connection.workspace_id)
```

> The SDK does **not** refresh automatically and sends each token request once — never add retry middleware to
> the connection. `refresh` raises `Assinafy::Error` rather than return a success without a new refresh token;
> handle it like `invalid_grant`.
>
> If a refresh fails without a clear answer — a timeout, a reset connection, a `5xx` — the server may have rotated
> the token without the response reaching you. Re-read the stored refresh token: if it is still the one you sent,
> **never send it again**; ask the user to connect again. Carry on only if another worker has since stored a
> different one. Only a failure that provably happened before the request was sent — DNS resolution, a refused
> connection, a failed TLS handshake — is safe to retry. On an API `401`, refresh once; if that fails, or on
> `invalid_grant`, ask the user to connect again.

A refresh token exists only when `offline_access` was requested *and* consented.

The authorize and token endpoints share 50 requests per minute per IP. A new application is unverified: the approval
screen says so and it can hold at most 25 active connections, one per user and workspace. Ask Assinafy to verify the
application before launching it beyond a pilot.

**5. Revoke on disconnect.** Revoke the refresh token in storage **now** — the latest one — then delete the stored
tokens:

```ruby
Assinafy::Client.new.oauth.revoke(
  token:           connection.reload.refresh_token,
  client_id:       ENV.fetch('ASSINAFY_CLIENT_ID'),
  token_type_hint: 'refresh_token'
)
connection.destroy!
```

Revoking a refresh token also invalidates the access tokens issued from it. Every revoke outcome returns `200` —
including an unknown, already-revoked, or rotated token — so revoking a stale copy can look successful while the
connection stays active.

**Discovery**, instead of hardcoding endpoints:

```ruby
client.oauth.protected_resource_metadata['authorization_servers']
# => ["https://auth.assinafy.com.br"]

client.oauth.authorization_server_metadata['code_challenge_methods_supported']
# => ["S256"]
```

`authorization_server_metadata` reaches a different host, so — like `/oauth/token` and `/oauth/revoke` — the SDK
sends it with no workspace credentials attached. An override URL must be an absolute HTTPS URL; anything else
raises `ValidationError`.

**Internal service clients.** The advertised RFC 8693 token-exchange grant is restricted to
Assinafy-provisioned confidential service clients. Marketplace apps use PKCE authorization code
and refresh. `client.oauth.token` accepts token exchange with `client_secret`, `subject_token`,
`subject_token_type`, and `resource`; it issues no refresh token.

**Errors.** OAuth routes answer with the flat RFC 6749 object rather than this API's envelope, so the SDK raises
`Assinafy::OAuthError` (a subclass of `Assinafy::ApiError`):

```ruby
begin
  tokens = Assinafy::Client.new.oauth.exchange_code(
    code: code, client_id: client_id, code_verifier: verifier, redirect_uri: callback_url
  )
rescue Assinafy::OAuthError => e
  e.error             # => "invalid_grant"
  e.error_description # => "The authorization code is invalid or has expired."
  e.context[:www_authenticate] # on a 403, names the missing scope
  raise
end
```

Any resource, not only these routes, puts that challenge in `context[:www_authenticate]`. Treat it as a prompt to
reconnect with that scope added, not as a retry; a `403` without it means another workspace, the user's role, or
an area OAuth tokens never reach.

## Complete document workflow

Every call below returns the SDK value after response-envelope handling. Use the
[API operation table](API_REFERENCE.md#api-operations) for each method's exact HTTP authentication,
parameters, request body, and success wire response.

### 1. Upload a document and wait for its metadata

```ruby
document = client.documents.upload({ file_path: './customer-agreement.pdf' })
document['name']   # => "customer-agreement.pdf"

document = client.documents.wait_until_ready(
  document.fetch('id'),
  max_wait_seconds:      60,
  poll_interval_seconds: 2
)
# => Document with a ready status and populated pages
```

The document is named after the uploaded file; rename it with `client.documents.rename(id, 'New name')`. For
in-memory data, pass `{ buffer: pdf_bytes, file_name: 'contract.pdf' }`. PDF, DOC, DOCX or ODT (Word and OpenDocument files
are converted to PDF), at most 25 MB: the SDK checks the extension and size, and a PDF's `%PDF-` header, before
sending. `wait_until_ready` raises `Assinafy::ValidationError` for
invalid interval values and `Assinafy::Error` for a failed terminal status or a timeout.
The high-level `upload_and_request_signatures` helper waits up to 30 seconds by default. For asynchronous
processing, pass `wait_for_ready: false` and poll separately with the required timeout. Its errors retain
the uploaded document and any created signer IDs in `error.context` for recovery without uploading again.

**Or select a template.** A template upload initially contains an `Editor` role. Configure at least one `Signer`
role and its fields in the Assinafy application before generating a document. Template uploads have the same
25 MB limit as documents.

```ruby
template = client.templates.get('template-id')
```

### 2. Create or reuse signers

```ruby
signer = client.signers.find_by_email('signer@example.com') ||
         client.signers.create(full_name: 'Example Signer', email: 'signer@example.com')

# A DigitalCertificate signer needs a CPF or CNPJ in government_id — set it at creation:
cert_signer = client.signers.create(
  full_name:     'Certificate Signer',
  email:         'cert-signer@example.com',
  government_id: ENV.fetch('ASSINAFY_SIGNER_GOVERNMENT_ID')
)
# ...or later: client.signers.update(signer['id'], government_id: '...')
```

Pass `idempotency_key:` to `documents.upload`, `signers.create`, `fields.create`, `tags.create`, `teams.create` or
`accounts.create` when a lost response could make your application repeat the call. Store a unique key per item and
reuse it: the API returns the item created first instead of a duplicate, or `404` if it was deleted since. With OAuth,
the token also needs the resource's `read` scope; without it the key is ignored and a repeat creates a duplicate.

```ruby
client.documents.upload({ file_path: './contract.pdf' }, idempotency_key: 'order-42-upload')
client.signers.create(full_name: 'Example Signer', email: 'signer@example.com', idempotency_key: 'order-42-signer')
```

### 3. Choose verification and notification methods

Each assignment signer has a **verification method** (how they prove identity before signing) and a
**notification method** (how they receive the invitation). The two are **coupled**: send one, both, or neither —
the missing side is inferred from the other, and when both are omitted both default to `Email`.

| Verification | How it works | Allowed notification | Cost per signer |
| --- | --- | --- | --- |
| `Email` *(default)* | One-time code (OTP) by email before signing | `Email` | 0 credits |
| `Whatsapp` | One-time code (OTP) over WhatsApp; needs `whatsapp_phone_number` and a paid plan | `Whatsapp` | The WhatsApp notification: 0.4 credits on Pro, 0.45 on other plans |
| `DigitalCertificate` | Signs with their own ICP-Brasil certificate (A1/A3), producing a qualified PAdES signature | `Email` **or** `Whatsapp` | The plan's certificate price + its notification |
| `IdDocumentFaceMatchBasic` | Government ID photos, a photo holding the ID and liveness; requires its account feature and a valid CPF in `government_id` | `Email` **or** `Whatsapp` | Free 1.5, Standard 1, Pro 0.5, other plans 0.25 credits + its notification |

- Send exactly one channel in `notification_methods` (a one-element array).
- The certificate charge appears in the cost breakdown under `SignatureDigitalCertificate` and the biometric one
  under `VerificationIdDocumentFaceMatchBasic`. In an envelope the certificate is charged on every document the
  signer signs and the biometric check once per signer. Resending a notification charges it again. Prices
  depend on the plan; `estimate_cost` returns the exact total.
- `DigitalCertificate` needs the Digital Certificate account feature (Standard and Pro plans), a CPF or CNPJ in the
  signer's `government_id`, a `method: 'virtual'` assignment, and the signer alone in its signing step. A collect
  assignment, including one inferred from a template with positioned signer fields, cannot use certificate
  signing. Direct assignment creation and estimation reject it with `ValidationError` code
  `digital_certificate_requires_virtual`. A CPF requires that person's certificate (an e-CPF, or an e-CNPJ naming
  them as legal representative); a CNPJ requires an e-CNPJ for that company, from any of its representatives.
- `AssignmentResource::VERIFICATION_METHODS` and `::NOTIFICATION_METHODS` publish the enums. `build_payload`
  validates values, pairings, and `step` locally, so a typo fails before the request is sent.

### 4. Estimate the cost

```ruby
request = {
  method: 'virtual',
  signers: [
    { id: signer.fetch('id'), verification_method: 'Email', notification_methods: ['Email'], step: 1 },
    { id: cert_signer.fetch('id'), verification_method: 'DigitalCertificate', notification_methods: ['Email'], step: 2 }
  ]
}
estimate = client.assignments.estimate_cost(document.fetch('id'), request)
raise 'Insufficient resources' unless estimate.fetch('has_sufficient_resources')
request[:max_total_credits] = estimate.fetch('total_credits')
```

Estimates accept signers described by method alone, without an `id`.

### 5. Create the assignment

```ruby
request[:message] = 'Please review and sign.'
request[:expires_at] = (Time.now + 7 * 86_400).utc.iso8601
request[:require_signature_image] = true
key = ENV.fetch('ASSINAFY_ASSIGNMENT_KEY') # Store a unique value with this document before sending.
assignment = client.assignments.create(document.fetch('id'), request, idempotency_key: key)
assignment['signing_urls'] # => [{ 'signer_id' => 'signer-id', 'url' => 'https://.../sign/...' }, ...]
```

After a lost response, repeat only `assignments.create` with the same document ID and key. The SDK sends
`Idempotency-Key` as a header. The service returns the current assignment without sending or charging again.
An OAuth token needs both `documents:write` and `documents:read` for this. Without read access the service
ignores the key. Repeating the entire upload workflow creates another document.

On `409`, use `error.error_code` to decide what to do. For `IdempotencyKeyInUse`, wait and reuse the key.
For `CreditCeilingExceeded`, estimate again and ask the user to approve the new price. The response includes
both costs in `error.response_data`.

```json
{"status":409,"code":"CreditCeilingExceeded","total_credits":1.5,"max_total_credits":1}
```

`virtual` has no positioned fields and is required for `DigitalCertificate`; `collect` adds `entries` of
positioned fields (see [Assignments](#assignments)). Virtual requires a non-empty `signers` array.
Collect infers signers from placed fields. List just the signers whose options change, or everyone if setting
steps. Scheduled sends require an explicit list. Steps are
all-or-none, positive, and contiguous from 1; equal steps sign in parallel, and each step is notified when the
previous one finishes. A certificate signer is alone in its step. Deadlines must be at least one hour ahead and no later than
`2106-02-07T06:28:15Z`. ISO timestamps without an offset use UTC. A date alone means 23:59 UTC.
Assignment creation, template generation and resets also accept Unix seconds as integers or numeric strings.
Use `0`, `'0'`, `''` or `nil` for no deadline. A reset always requires the last argument.
Use each contact ID once unless the signer has [two capacities](#two-signing-capacities).

For collect estimates the SDK counts distinct field signers and supplies the default pricing descriptor
for each inferred signer. A method-only estimate needs one descriptor per signer. Template estimates
send role IDs, methods, capacities, steps, embedding and the `require_signature_image`, `hide_signers` and
`hide_signer_count` flags. Keep names, email addresses, team IDs and idempotency keys for creation.

Bind at least one signer to each `Signer` role. Several distinct contacts can sign in one role, with an entry
each. Supply a `CopyReceiver` entry only for someone who should receive
a copy. Fill `Editor` fields through `editor_fields: [{ field_id: 'field-id', value: 'Text' }]`; a value is text, a
number or `true`. Processing creates the assignment after upload.

```ruby
role_signer = {
  role_id:              template.fetch('roles').find { |role| role['assignment_type'] == 'Signer' }.fetch('id'),
  id:                   signer.fetch('id'),
  verification_method:  'Email',
  notification_methods: ['Email']
}

client.documents.estimate_cost_from_template(template.fetch('id'), [role_signer])
template_document = client.documents.create_from_template(
  template.fetch('id'), [role_signer],
  name: 'customer-agreement.pdf', message: 'Please review and sign.',
  idempotency_key: 'template-request-id'
)
# Initial response: status "uploaded", assignment nil; processing creates the assignment afterward.
# Follow document status/webhooks until pending_signature or failed.
# wait_until_ready waits for metadata and can return before the template assignment exists.
```

Template creation also accepts `email` and `name` for a role instead of an existing signer `id`; the server reuses
or creates the signer. Keep the same `idempotency_key` after a lost response to avoid duplicate documents and
charges. `max_total_credits` can cap creation costs; a higher actual price returns `409` with
`error_code == 'CreditCeilingExceeded'`, creating and charging nothing.

**Shortcut.** `Client#upload_and_request_signatures` bundles upload, waiting, signer creation (including
`government_id`), and a virtual assignment. Each signer Hash may also carry its `verification_method`,
`notification_methods`, `step`, `sign_as` and `embedded`. The whole request is validated before anything is
uploaded, including that each signer has the email or WhatsApp number its notification needs:

```ruby
result = client.upload_and_request_signatures(
  source:            { file_path: './contract.pdf' },
  signers:           [{ full_name: 'Alice Silva', email: 'alice@example.com', step: 1 },
                      { full_name: 'Bruno Lima', email: 'bruno@example.com', government_id: '000.000.000-00',
                        verification_method: 'DigitalCertificate', notification_methods: ['Email'], step: 2 }],
  message:           'Please sign.',
  expires_at:        '2099-12-31T23:59:00Z',
  max_total_credits: 5
)
result[:document]['id']   # => "document-id"
result[:signer_ids]       # => ["signer-id", "certificate-signer-id"]
```

It is not transactional: on a later failure, `e.context[:document]` and `e.context[:signer_ids]` list what was
created so you can clean up.

#### Two signing capacities

A contact can sign an assignment in two capacities with one invitation, one verification and one charge.
Use the exact same contact ID twice, two distinct explicit `sign_as` values and matching verification,
notification, step and embedding settings. Changing the ID's case or adding trailing spaces is invalid.

```ruby
roles = %w[Party Witness].map { |capacity| { id: signer.fetch('id'), sign_as: capacity } }
request = { method: 'virtual', signers: roles, require_scroll_to_end: true }
price = client.assignments.estimate_cost(document_id, request)
assignment = client.assignments.create(document_id, request.merge(max_total_credits: price.fetch('total_credits')))
# One entry in assignment['signers'] and two in assignment['items']
client.documents.signer_capacities(document_id)
# => [{ 'signer_id' => 'signer-id', 'sign_as' => 'Party' }, { 'signer_id' => 'signer-id', 'sign_as' => 'Witness' }]
```

For `collect`, set `sign_as` on each field belonging to that contact and place at least one field for each
capacity. Use one capacity per envelope signer or template signing role. An envelope applies it to later
documents too. Template copy receivers ignore it.

#### Hidden signers

On a paid plan, `hide_signers: true` keeps signers from seeing one another, and `hide_signer_count: true` also
withholds how many there are. Use them on assignments, envelopes, scheduled sends, template documents and
`upload_and_request_signatures`. They cannot be combined with a `DigitalCertificate` signer.

```ruby
request = { method: 'virtual', signers: %w[signer-a signer-b], hide_signers: true, hide_signer_count: true }
client.assignments.estimate_cost(document_id, request) # 403 PlanRestricted when the plan does not include it
client.assignments.create(document_id, request, idempotency_key: key)
# => { ..., 'hide_signers' => true, 'hide_signer_count' => true }
```

The workspace, approvers and copy receivers still see everyone. Signers still see who sent the document, even when the
sender also signs, and a signer who watches the document is told who declined. Names written in the document itself
stay visible.

#### Approvals and recipient changes

On a paid plan, use `approvers` to require review before the first signing step. Include at least one
signer. Each approver is a distinct workspace contact with `id` and optional `verification_method`
(`Email` by default or `Whatsapp`). A signer with `sign_as: 'Approve'` still signs the document.

```ruby
request = {
  method: 'virtual', signers: [{ id: 'signer-id' }],
  approvers: [{ id: 'reviewer-id', verification_method: 'Email' }],
  allow_handoff: true
}
cost = client.assignments.estimate_cost(document_id, request)
raise 'Insufficient resources' unless cost.fetch('has_sufficient_resources')
assignment = client.assignments.create(document_id, request.merge(max_total_credits: cost.fetch('total_credits')))
```

The same options work with `assignments.schedule` and `upload_and_request_signatures`. Envelopes
accept `allow_handoff` for the whole invitation. The default is false. After verification, read the role
using the participant's access code. The SDK sends only the `signer-access-code` query credential.

```ruby
workflow = client.signers.workflow(signer_access_code: code)
# => { 'role' => 'approver', 'handoff' => nil }
# or { 'role' => 'signer', 'handoff' => { 'documents' => [{ 'id' => 'doc-a', 'name' => 'contract.pdf' }],
#                                         'channels' => ['Email'], 'credits' => 0 } }
if workflow.fetch('role') == 'approver' && approved_by_participant
  client.signers.approve(signer_access_code: code, scrolled_to_end: reached_end)
end
```

Approval records a review without signing. Pass `scrolled_to_end: true` only after the participant reaches
the end. A rejection via `assignments.decline(document_id, assignment_id, decline_reason: reason,
signer_access_code: code)` stops the document. Everyone must approve before signing starts.

A verified Email or Whatsapp signer can transfer once if `workflow['handoff']` is present. Show the
pending documents and channels to the signer. Submit their confirmed list in order and include the
recipient details for the original channels. A successful transfer expires the old pending links.
The original channels apply at the prices in effect at the transfer. An envelope transfer covers all remaining eligible documents
for one invitation charge.

```ruby
client.signers.handoff(
  signer_access_code: code, document_ids: workflow['handoff']['documents'].map { |document| document['id'] },
  full_name: 'Alex Lee', email: 'alex@example.com', reason: 'New contact'
)
```

For a sender-initiated change, preview the current participant using workspace credentials. Check the
ordered pending documents, channels and credits before confirming. The new contact must already exist.
The SDK sends its ID as `signer_id` in the body. The original participant stays in the path.

```ruby
preview = client.assignments.replacement_preview('doc-a', 'original-id')
# => { 'documents' => [{ 'id' => 'doc-a', 'name' => 'contract.pdf' }, { 'id' => 'doc-b', 'name' => 'annex.pdf' }],
#      'channels' => ['Email'], 'credits' => 0 }
# After confirming the displayed list and price
client.assignments.replace_signer(
  'doc-a', 'original-id', document_ids: ['doc-a', 'doc-b'],
  replacement_signer_id: 'new-id', reason: 'Change of responsibility', max_total_credits: 0
)
```

Replacement preserves existing signatures and fields. On a `409`, read the workflow or preview again
and ask the participant or sender to confirm the current state. `approve`, `handoff` and `replace_signer`
return `[]` on success.

### 6. The signer experience

The signer receives an access link through the notification channel. Signer-facing calls use
`signer-access-code` as a query parameter, with workspace credentials removed. The code remains usable during
signing and closes 30 minutes after that signer is done; an envelope code closes after all their documents are
done. After closure, document reads return only signer status, theme/logo and certified-copy delivery remain
available, and other signer calls return `410`.

```ruby
signing = Assinafy::Client.new(base_url: ENV.fetch('ASSINAFY_BASE_URL'))
access_code = ENV.fetch('ASSINAFY_SIGNER_ACCESS_CODE')

signer_data = signing.signers.self_data(signer_access_code: access_code)
signing.signers.accept_terms(signer_access_code: access_code) unless signer_data['has_accepted_terms']

signing_document = signing.assignments.signer_document(signer_access_code: access_code, has_accepted_terms: true)
signing.signers.confirm_data(
  signing_document.fetch('id'), { email: 'signer@example.com', has_accepted_terms: true },
  signer_access_code: access_code
)
signing.signers.verify_email(                      # the OTP from email or WhatsApp
  verification_code:  ENV.fetch('ASSINAFY_VERIFICATION_CODE'),
  signer_access_code: access_code
)
unless signer_data['has_signature']
  signing.signers.upload_signature(File.binread('signature.png'), signer_access_code: access_code, type: 'signature')
end

signing.assignments.sign(
  signing_document.fetch('id'), signing_document.dig('assignment', 'id'), [], signer_access_code: access_code
)
# sign_multiple is also available for batches of virtual documents.
```

### Signature images

Set `require_signature_image: true` on `assignments.create`, `assignments.schedule`, `upload_and_request_signatures`,
`envelopes.create`, `envelopes.schedule` or `documents.create_from_template` to require an image for virtual
signatures. Later envelope additions inherit the requirement. Passing `false` or omitting the flag leaves the
image optional. Pricing is unchanged. Certificate signers use the hosted flow without drawing an image.

Check `signer_data['has_signature']` before asking for an image. An existing image counts. If the signer has
none, collect their PNG or JPEG, then use `upload_signature` as above. The request sends raw bytes to
`POST /signature?type=signature&signer-access-code=...` and returns `[]` on success. Without a required image,
`assignments.sign` and `signer_documents.sign_multiple` raise `ApiError` with status `400` and code `SignatureMissing`.

For a collect assignment, upload both the signature and initial images, then
submit required item values through `assignments.sign`. This example places only signature fields; add values
matching each field's type for other editable fields. Omit read-only dates, which the server fills:

```ruby
signing.signers.upload_signature(File.binread('initial.png'), signer_access_code: access_code, type: 'initial')
items = signing_document.fetch('assignment').fetch('items')
collect_items = items.select { |item| item.dig('field', 'type') == 'signature' }.map do |item|
  { item_id: item.fetch('id'), field_id: item.dig('field', 'id'), page_id: item.dig('page', 'id'), value: 'Accepted' }
end

signing.assignments.sign(
  signing_document.fetch('id'), signing_document.dig('assignment', 'id'), collect_items,
  signer_access_code: access_code
)

# To decline instead:
signing.assignments.decline(
  signing_document.fetch('id'), signing_document.dig('assignment', 'id'),
  decline_reason: 'Terms differ from the proposal', signer_access_code: access_code
)
```

**Biometric signers** use `verification_method: 'IdDocumentFaceMatchBasic'` with exactly one Email or Whatsapp
notification in virtual/collect assignments or template generation. Store a valid CPF in the signer's
`government_id` first and call `estimate_cost` or `estimate_cost_from_template` for the current price.
The OTP example above applies to Email/Whatsapp. For biometrics, read the verification state and collect explicit
biometric-processing consent before starting:

```ruby
state = signing.signers.identity_verification(signer_access_code: access_code)
# => { 'can_start' => true, 'status' => nil, 'url' => nil, 'expires_at' => nil, 'completed_at' => nil }

# After the signer explicitly consents to biometric processing:
session = signing.signers.start_identity_verification(consent: true, signer_access_code: access_code)
# => { 'id' => 'verification-id', 'url' => 'https://verify.assinafy.com.br/c/session#t=token-placeholder',
#      'expires_at' => '2026-10-16T13:00:00Z' }
```

Open the capture URL unchanged, including its `#t=` fragment. It is a bearer link: keep it out of logs and browser
storage. For an existing Pending session, use the URL from `identity_verification`. `can_start` is true only
before any session or after Expired; restarting an Expired session costs nothing extra. Declined or Abandoned
requires a new document and assignment, and that signer can no longer be reminded.

InReview lets the signer view, confirm data and sign while account review holds certification. After all signers
sign, the document can be `pending_identity_review`. The account reviewer uses an API key:

```ruby
review = client.assignments.identity_review(document.fetch('id'), assignment.fetch('id'), signer.fetch('id'))
# => SignerIdentityReview: status, reason_codes, evidence_available, expected, document, matches,
#    checks, images, ruleset_version, evidence_sha256 and decision metadata
image = client.assignments.identity_review_image(document.fetch('id'), assignment.fetch('id'), signer.fetch('id'), 'face')
# => JPEG, PNG or PDF bytes, depending on the name listed in review['images']; do not cache

# After the reviewer checks the evidence:
client.assignments.decide_identity_review(
  document.fetch('id'), assignment.fetch('id'), signer.fetch('id'), decision: 'Approved', note: 'Identity checked'
)
```

`decision: 'Rejected'` cancels the document and notifies signers and copy receivers. The optional note accepts at
most 2000 characters, goes to activities and the provider, and is never shown to the signer. Images exist only
during InReview. Observe signer_identity_review_required, signer_identity_review_approved,
signer_identity_review_rejected, signer_identity_verified and signer_identity_verification_failed events.
Third-party OAuth apps can read the review summary with `documents:read`; they cannot fetch evidence images or
submit the human review decision. For envelopes, one biometric check covers the signer's documents; rejection
cancels the whole envelope and notifies each recipient once.

**A1/A3 certificate signers** complete their signature in Assinafy's hosted signing flow, opened from
`assignment['signing_urls']`: they accept the terms, confirm their data, and sign with their A1 or A3 certificate
through the Web PKI browser extension. The ordinary signing endpoint rejects certificate signers, and the SDK does
not wrap the Web PKI handshake (`/signers/certificate/start`, `/signers/certificate/complete`), whose schemas are
not part of the OpenAPI contract. Once it completes, the `pades` artifact returns the qualified signature.

### 7. Receive webhooks

An account can have 1 webhook endpoint, or up to 3 on paid plans. Each has its own distinct URL, event list, and
signing setting, and every active endpoint subscribed to an event receives it.

```ruby
client.webhooks.list_event_types   # => [{ 'id' => 'document_ready', 'description' => '...' }, ...]

endpoint = client.webhooks.create_endpoint(
  url:             'https://app.example.com/webhooks/assinafy',
  email:           'ops@example.com',          # delivery-failure notices
  events:          %w[document_ready signer_signed_document signer_rejected_document],
  name:            'ERP',
  signing_enabled: true
)
secret = endpoint.fetch('secret') # returned once on creation; store it immediately, including for OAuth apps
```

- `create_endpoint` requires `url`, `email`, and `events`; `name`, `is_active` (default `true`), and
  `signing_enabled` (default `false`) are optional. Unknown keys raise `ValidationError` locally.
- Creating one past the plan limit answers `403`; a URL another endpoint already uses answers `400`.
- `update_endpoint(id, payload)` changes only the fields sent. `signing_enabled: true` creates a secret when the
  endpoint has none and keeps the current one otherwise; `false` discards it.
- `rotate_endpoint_secret(id)` returns a new secret; the old one stops working immediately. Pass
  `keep_previous: true` for 24 hours of signatures from both secrets while receivers switch.
- Reading a secret requires an API key. Rotation is available to OAuth apps with
  `webhooks:write`, including recovery of a lost secret. Both methods answer `400` when signing is disabled.
- Enabling signing with `update_endpoint` returns the new secret once. Store it before using the endpoint.
- `list_endpoints(url: registered_url)` filters by exact URL; `delete_endpoint_by_url(registered_url)` removes
  that endpoint and returns `nil` (`404` when no endpoint matches).

**Delivery contract.** Each delivery is a `POST` with an `application/json` body and the headers `webhook-id`
(identical on every attempt of the same event to the same endpoint — deduplicate on it), `webhook-timestamp`
(Unix seconds), and, when signing is enabled, `webhook-signature`. Any `2xx` is success. Network failures,
timeouts, `408`, `429` and `5xx` get up to six attempts about ten minutes apart; other statuses are final.
After ten failed deliveries in a row the endpoint pauses. Probes follow after 3, 15 and 60 minutes, then every
six hours; while the endpoint is active, success releases queued events oldest first. Updating its URL or setting `is_active: true` also lifts
the pause. `retry_dispatch` sends now; `test_endpoint` sends a separate `webhook_test` without changing the pause.
An event still being retried when a pause began is not sent once it is more than seven days old.
Delivery history is retained for seven days and captures up to 2,000 bytes of the response body.

**Verifying signatures.** Signatures follow [Standard Webhooks](https://www.standardwebhooks.com): space-separated
`v1,<base64 HMAC-SHA256>` entries over `"{webhook-id}.{webhook-timestamp}.{raw body}"`, keyed with the
base64-decoded part of the secret after `whsec_`. `verify_delivery` checks them in constant time and rejects
timestamps more than 5 minutes from the local clock (`tolerance:` changes the window):

```ruby
class AssinafyWebhooksController < ActionController::API
  VERIFIER = Assinafy::Support::WebhookVerifier.new(ENV.fetch('ASSINAFY_WEBHOOK_SECRET'))

  def create
    raw_body = request.raw_post
    return head(:unauthorized) unless VERIFIER.verify_delivery(raw_body, request.headers)

    webhook_id = request.headers['webhook-id']
    return head(:ok) if AssinafyEvent.exists?(webhook_id: webhook_id)   # already processed

    event = VERIFIER.extract_event(raw_body)
    AssinafyEvent.create!(webhook_id: webhook_id, kind: VERIFIER.event_type(event), body: raw_body)
    ProcessAssinafyEventJob.perform_later(webhook_id)
    head :ok
  end
end
```

In plain Rack (Sinatra, Roda), pass the env: `VERIFIER.verify_delivery(request.body.read, request.env)` — the
`HTTP_WEBHOOK_ID` form is accepted, as is a plain Hash. `verify_delivery` returns `false` — never raises — for a
missing or malformed secret, a missing header, a wrong signature, or a stale timestamp. Always pass the **raw**
body exactly as received. `client.webhook_verifier` is a verifier built from the client's `webhook_secret`.

`extract_event` parses the body (or returns `nil`); `event_type`, `event_payload`, `event_object` (the entity acted
on), and `event_subject` (the actor) read the envelope `{ id, event, message, payload, origin, created_at,
subject, object, account_id }`. `subject` and `object` carry a `type` (`User`, `Signer`, `Account`, `Document`, or
`Template`). Body timestamps are Unix seconds. Events without parameters can have `payload: []` or `payload: nil`.
`event_payload` preserves both values. Read the affected entity through `event_object`. See the
[webhook event fields](API_REFERENCE.md#webhook-event-payloads) for each event.

`verify(raw_body, hex_signature)` remains only for receivers whose own gateway signs bodies with a hex
HMAC-SHA256 shared secret.

Give the webhook event table a unique index on `webhook_id`, process events idempotently, and arrange durable
job delivery before acknowledging the request so concurrent retries or a failed enqueue cannot lose an event.

### 8. Track progress, download, and verify

```ruby
document_id = document.fetch('id')

client.documents.signing_progress(document_id)  # => { signed: 1, total: 2, pending: 1, percentage: 50.0 }
client.documents.fully_signed?(document_id)
client.documents.activities(document_id)        # => one page of Array<DocumentActivity>
client.documents.activities_page(document_id, page: 1, per_page: 20) # => { data:, meta: }

signed_pdf = client.documents.download(document_id, 'certificated')
# also 'original', 'certificate-page', 'bundle' (zip), and 'pades' for certificate-signed documents

verification = client.documents.verify('signature-hash-from-assinafy')
verification['is_valid']        # => true
verification['agreement_code']  # printed on the document certificate
```

`verify` returns Assinafy's verification result. It does not independently validate the PDF signature or its
certificate chain; see [Authentication and safety](API_REFERENCE.md#authentication-and-safety).

### 9. Cancel or clean up

```ruby
client.documents.cancel(document_id)   # pending_signature/pending_identity_review -> rejected_by_user, kept
client.documents.delete(document_id)   # removes it; a pending document is cancelled first
client.signers.delete(signer.fetch('id'))
client.webhooks.delete_endpoint(endpoint.fetch('id'))
```

`cancel` notifies the signers and owner and keeps the document, its files and history. A fully signed document
answers `409` (`DocumentClosed`); a document of an open envelope answers `409` (`EnvelopeOpen`) — cancel the
envelope or remove the document from it instead. Delete only resources your application owns, after downstream
work is complete; keep shared signer and template data. Some resources return `409` while processing or while
still referenced.

### 10. Handle errors

```ruby
begin
  client.documents.details(document_id)
rescue Assinafy::ValidationError => e
  warn e.errors.inspect
rescue Assinafy::ApiError => e
  warn "Assinafy returned #{e.status_code}: #{e.message}"
  sleep(e.retry_after) if e.status_code == 429 && e.retry_after # also e.rate_limit => { limit:, remaining:, reset: }
rescue Assinafy::NetworkError => e
  warn "Network failure: #{e.message}"
end
```

See [Errors](#errors) for the full hierarchy.

## Resource reference

`Assinafy::Client` exposes the API resources below plus the local `webhook_verifier` helper:

| Accessor                    | What it covers                                                     |
| --------------------------- | ------------------------------------------------------------------ |
| `client.oauth`              | OAuth 2.1 token exchange, refresh, revocation, userinfo, discovery |
| `client.accounts`           | Account CRUD, theme, KPI stats, brand logo                         |
| `client.users`              | User profile, notification preferences, cross-account KPIs         |
| `client.teams`              | Team visibility, membership, moves and deletion |
| `client.scheduled_sends`    | List pending sends, cancel them or send now |
| `client.documents`          | Upload, list, search, rename, download, delete, verify, tags       |
| `client.envelopes`          | Send several documents together, estimate, reorder, cancel and download |
| `client.contracts`          | Contract terms, amendments, renewals, terminations                 |
| `client.signers`            | Workspace contacts, identity, approval and handoff |
| `client.signer_documents`   | Signer-authenticated multi-document operations + search            |
| `client.assignments`        | Assignment creation, pricing, signing, rejection, reminders and signer replacement |
| `client.templates`          | Template creation (file upload), get, list, update, delete         |
| `client.tags`               | Workspace tags                                                     |
| `client.fields`             | Field definitions + validation + type catalog                      |
| `client.webhooks`           | Webhook endpoints, signing secrets, event catalog, deliveries, retries |
| `client.webhook_verifier`   | Standard Webhooks signature verification for received deliveries   |

### Accounts

```ruby
client.accounts.list                                  # { data: [...] } — no pagination meta
client.accounts.get                                   # the current account (or pass an id)
client.accounts.get(expand: 'signing_features')        # includes available signing features
client.accounts.create(name: 'Acme Inc.')
client.accounts.update({ name: 'Acme Renamed', primary_color: '112233' })
client.accounts.delete(force: true, account_id_override: 'account-id')
client.accounts.theme                                 # { account_name, primary_color, secondary_color, logo }
client.accounts.stats(granularity: 'monthly', month: '2026-06')  # account KPI rows
client.accounts.upload_logo({ file_path: './logo.png' })
client.accounts.download_logo                          # raw bytes; raises ApiError on HTTP 404 when unset
client.accounts.delete_logo
client.accounts.usage # plan, type, documents_renewal_date, balances and features (id, code and name)
client.accounts.notification_policy # { 'editable' => true, 'owners_receive_all' => false, 'events' => { ... } }
client.accounts.update_notification_policy(events: { SignerViewed: false }, owners_receive_all: true)
```

To require MFA for workspace members in Assinafy apps, an owner who already uses MFA can call
`client.accounts.update(require_mfa: true)`. The SDK sends `{"require_mfa":true}` and returns the updated
account. An owner without MFA receives `409 OwnerMfaRequired`. An explicit `false` disables the policy.
API keys and third-party OAuth tokens are unaffected.

Usage and notification policy are unavailable to third-party OAuth applications. Policy writes require an owner;
they merge only supplied event flags. A disabled workspace event suppresses it across channels even when a
member enables it. `SignerIdentityReviewRequired: false` disables only push; its email is always sent.

### Account identity

Workspace owners can read and save the person or company behind the account. OAuth apps receive `403`.
Before the first save, all fields are null, including each address field. Provide the full required identity
once, then send just the changes. The API validates the CPF or CNPJ and required address details.

```ruby
identity = client.accounts.identity
client.accounts.update_identity(
  name: 'Example', taxpayer_id: taxpayer_id, phone_number: phone_number, email: 'owner@example.com',
  address: { line1: 'Rua Exemplo', house_number: '10', neighborhood: 'Centro', postal_code: postal_code }
)
client.accounts.update_identity(email: 'contact@example.com')
# => AccountIdentity with the saved address and updated contact details
```

### Teams and visibility

A team with `visibility: 'team'` shares its documents with its members. With `'sender'` each member sees
only their own sends. Owners see every team. Hidden documents and envelopes are omitted from lists and
return `404` on direct reads. On plans without Teams, creation and filing under a team return
`403 PlanRestricted`. Existing restrictions remain until an owner removes them.

```ruby
client.teams.list # => Array of Team objects
team = client.teams.create(name: 'Legal', visibility: 'sender')
id = team.fetch('id')
client.teams.update(id, name: 'Legal affairs')
added = client.teams.add_members(id, [member_id]) # => { 'team' => ..., 'credentials' => [...] }
client.documents.upload('contract.pdf', team_id: id)
client.templates.set_team(template_id, id) # PUT {"team_id":"legal"} returns the updated Template
client.documents.create_from_template(template_id, [role_signer]) # inherits the template's team
client.documents.set_team(document_id, id)
client.envelopes.set_team(envelope_id, id)
```

Use `templates:write` to move a template into a team you belong to as its creator, or into any team as
an owner. Every member sees team templates, even with `sender` visibility. The creator and owners retain access.
New sends inherit the template's team. A different `team_id` returns `400`. Earlier sends stay where they were.
Only owners can call `client.templates.set_team(template_id, nil)` to restore workspace visibility.
The body is `{"team_id":null}` and the returned template has `team_id: nil`.

Pass the team at upload to restrict initial visibility. Move an envelope through `envelopes.set_team` to
move all its documents together. An owner can pass `nil` for workspace visibility.
A sender can move their own documents to a team they belong to. For envelopes this includes ownership of
every document previously removed.

```ruby
client.teams.remove_member(id, member_id)
client.teams.move(id, destination_id) # => { 'documents' => 2, 'envelopes' => 1, 'templates' => 1 }
client.teams.delete(id)              # => { 'deleted' => true } or 409 if contents remain
```

Bulk moves keep scheduled delivery times. For a single operation use `teams.delete(id, move_to: destination_id)`.
Only `move_to: ''` explicitly clears the team on deletion. For `teams.move(id, nil)` the JSON destination is null.

Only owners outside third-party OAuth apps may read or change how far an existing credential reaches.
A `true` flag grants visibility across all teams and requires the Teams feature. A `false` flag follows
the member's own access. OAuth apps get an empty `credentials` array from `add_members`.

```ruby
client.accounts.member_credentials(member_id)
# => { 'api_key' => false, 'oauth_grants' => [{ 'id' => 'grant', 'client' => 'App', 'workspace_wide' => true }] }
client.accounts.update_member_credentials(member_id, api_key: false, oauth_grants: { 'grant' => false })
# => { 'api_key' => false, 'oauth_grants' => [{ 'id' => 'grant', 'client' => 'App', 'workspace_wide' => false }] }
```

### Users

```ruby
client.users.me # => { 'user' => AuthUser, 'accounts' => [AuthAccount] }. OAuth apps use oauth.userinfo.
client.users.stats(granularity: 'daily', month: '2026-06')  # cross-account KPI rows
client.users.notification_preferences                 # returns all sixteen email preferences
client.users.update_notification_preferences(PlanLimitNear: false, PlanLimitReached: true)
client.users.push_preferences                        # eight phone-push preferences; separate from email
client.users.update_push_preferences(SignerViewed: false) # partial request; returns the full push map
```

Email and push preferences apply to the user across workspaces. They accept boolean values and reject unknown
keys or an empty update. These personal settings are unavailable to third-party OAuth applications.

Use `SignerEmailFailed` for undeliverable signing invitations. The user and workspace settings accept it,
while phone push preferences do not. A successful assignment can still have a failed delivery.

```ruby
client.users.update_notification_preferences(SignerEmailFailed: true) # returns the full email map
client.accounts.update_notification_policy(events: { SignerEmailFailed: true }) # owner only
client.documents.notification_history(document_id) # inspect status, error_code and error_message per recipient
```

Owners of Free workspaces can choose whether to receive email when they approach the monthly document
limit (`PlanLimitNear`) or use the last document (`PlanLimitReached`). Each notice goes out at most once
per month per workspace. Only `users.update_notification_preferences` accepts these two flags.

Both stats methods validate `granularity` (`monthly` or `daily`) and `month` (`YYYY-MM`) locally; daily statistics
require `month`. They return rows
with `period`, `documents_uploaded`, `documents_sent`, `signature_requests`,
`signature_requests_notification_email`, `signature_requests_notification_whatsapp`,
`signature_requests_notification_bypass`, `signature_requests_verification_email`,
`signature_requests_verification_whatsapp`, `signature_requests_verification_bypass`,
`signature_requests_verification_digital_certificate`, `signature_requests_viewed`,
`signature_requests_completed`, and `documents_certified`.

### Document retention

Use an owner's API key. Third-party OAuth apps cannot use these routes. Owners on any plan can list
and restore documents hidden by retention. Reading or changing the period, inspecting a document's
retention and keeping a document require an eligible Pro or Enterprise plan or an Enterprise contract.

```ruby
client.accounts.document_retention # => { 'period' => nil }
client.documents.retention('doc')  # => { 'deletes_on' => '2027-01-08', 'kept' => false }
client.accounts.hidden_documents(page: 1, per_page: 20)
# => { data: [{ 'id' => 'hidden-doc', 'name' => 'Agreement.pdf',
#              'hidden_on' => '2027-01-08', 'erases_on' => '2027-02-07' }],
#      meta: { current_page: 1, per_page: 20, total: 1, last_page: 1 } }
```

**Changing the period affects documents that already finished.** The period starts on completion,
decline, cancellation or expiry. The API warns owners seven days before hiding a document and schedules
erasure 30 days after hiding. Documents under contract tracking, open envelopes and documents awaiting
signatures, review or certification stay visible. Use the following writes independently.

```ruby
client.accounts.update_document_retention('P12M') # {"period":"P12M"} => { 'period' => 'P12M' }
client.accounts.update_document_retention(nil)    # {"period":null} => { 'period' => nil }
client.documents.keep('doc')                      # no body => { 'deletes_on' => nil, 'kept' => true }
client.accounts.restore_hidden_document('hidden-doc') # no body => { 'deletes_on' => nil, 'kept' => true }
```

Choose `P3M`, `P6M`, `P12M`, `P24M` or `P60M`. Pass `nil` explicitly to stop future hiding.
Already hidden documents still need restoration. Restoring returns a document to its team and keeps it
permanently exempt, as does `keep` for a visible document. A member-deleted document returns 404.
Once erasure starts, restoration returns 410. Hash verification can still return `erased_at`.

### Documents

```ruby
client.documents.statuses                                    # GET /documents/statuses
client.documents.list(page: 1, per_page: 20, status: 'pending_signature')
client.documents.list(tags: ['tag-id-1', 'tag-id-2'])        # documents carrying every listed tag
client.documents.list(envelope_id: 'envelope-id')             # documents in an envelope
client.documents.search('contract')                          # lightweight GET .../documents/search
client.documents.search('contract', method: 'virtual', tags: %w[tag-a tag-b], status: %w[pending_signature certificated])
client.documents.search('contract', expand: 'awaiting_certification')
# => { data: [{ 'id' => 'doc', 'status' => 'pending_signature', 'awaiting_certification' => true, ... }], ... }
client.documents.upload({ file_path: './contract.pdf' })     # named after the file
client.documents.upload({ buffer: pdf_bytes, file_name: 'contract.pdf' })
client.documents.rename('document-id', 'renamed.pdf')        # PATCH /documents/{id}
client.documents.get('document-id')                          # alias of .details
client.documents.details('document-id', expand: ['envelope_id', 'envelope'])
client.documents.details('document-id', signer_access_code: 'code') # signer auth; no workspace credentials
client.documents.wait_until_ready('document-id', max_wait_seconds: 60)
client.documents.activities('document-id')
client.documents.activities_page('document-id', sort: '-id', page: 1, per_page: 20)
client.documents.thumbnail('document-id')                    # binary PNG/JPEG
client.documents.thumbnail('document-id', artifact: 'certificated') # rendered signed content
client.documents.download('document-id', 'certificated')     # binary PDF
client.documents.download('document-id', 'pades')            # signed PAdES artifact
client.documents.download_page('document-id', 'page-id')
client.documents.download_page('document-id', 'page-id', artifact: 'certificated')
client.documents.download('document-id', signer_access_code: 'code') # signer auth; original only
client.documents.thumbnail('document-id', signer_access_code: 'code')
client.documents.download_page('document-id', 'page-id', signer_access_code: 'code')
client.documents.cancel('document-id')                       # stop signing and keep the document
client.documents.delete('upload-id', unassigned_only: true) # 409 DocumentAssigned if already assigned
client.documents.delete('document-id')                       # cancels a pending document first
client.documents.verify('signature-hash')
client.documents.public_info('document-id')
client.documents.send_token('document-id', recipient: 'signer@example.com')
client.documents.list_tags('document-id')
client.documents.list_tags('document-id', expand: %w[in_use documents_count])
client.documents.replace_tags('document-id', ['Contracts', 'Sales'])
client.documents.append_tags('document-id', ['Urgent'])
client.documents.detach_tag('document-id', 'tag-id')

client.documents.create_from_template(
  'template-id',
  [{ role_id: 'role-id', id: 'signer-id', verification_method: 'Email', notification_methods: ['Email'] }],
  { name: 'Contract', message: 'Please sign', expires_at: '2099-12-31T23:59:00Z' }
)
client.documents.estimate_cost_from_template('template-id', [{ role_id: 'role-id', verification_method: 'Whatsapp' }])

client.documents.fully_signed?('document-id')
client.documents.signing_progress('document-id')   # => { signed: 1, total: 2, pending: 1, percentage: 50.0 }
```

An Array `tags` filter is sent as comma-separated tag IDs. Use tag names for `replace_tags` and `append_tags`,
up to 1,000 per request.
The API can create a new tag for an unknown name. Use the returned ID to detach a tag.

Activities default to twenty per page. `activities` preserves the Array return; `activities_page` exposes the
pagination headers so callers can traverse every event. Signed thumbnails/pages use `artifact: 'certificated'`
with workspace credentials. The first render can wait up to thirty seconds, then return `503` with `Retry-After`;
the SDK does not retry. These renders carry `Cache-Control: no-store`. Certificate pages have no document page
IDs, and the qualified certificate seal is available in the `pades` artifact.
Signer access-code authentication is also accepted by details, original downloads, thumbnails and page images;
document expansions and `artifact: 'certificated'` still require workspace authentication.

### Envelopes

One envelope can hold up to 2,000 fields and 100 copy recipients across its documents.
Each virtual document counts one field per signer. Later additions inherit `require_signature_image` and the
hidden-signer options. All documents must belong to the same team, or to none.

Send up to 20 prepared documents to up to 20 existing signers in one invitation. Each document retains its own
assignment, status and artifacts. All envelope signers sign in parallel; no `step` is accepted.

```ruby
request = {
  name: 'Agreement and annex',
  reminder: 'weekly',
  signers: [{ id: 'signer-id', verification_method: 'Email', notification_methods: ['Email'] }],
  documents: [
    { id: 'agreement-id', signer_ids: ['signer-id'] },
    { id: 'annex-id', signer_ids: ['signer-id'] }
  ]
}
estimate = client.envelopes.estimate_cost(request)
envelope = client.envelopes.create(
  request.merge(max_total_credits: estimate.fetch('total_credits')), idempotency_key: 'envelope-request-id'
)
# => { 'id' => 'envelope-id', 'name' => 'Agreement and annex', 'message' => nil,
#      'documents' => [...], 'counts' => { 'pending_signature' => 2 },
#      'signing_urls' => [...], 'created_at' => '2026-11-11T12:00:00Z' }

client.envelopes.list(status: 'open') # { data: [...], meta: { ... } }
client.envelopes.get(envelope.fetch('id'))
client.envelopes.update(envelope.fetch('id'), document_ids: %w[annex-id agreement-id], message: nil)
client.envelopes.activities(envelope.fetch('id')) # paginated events with document_id/document_name
client.envelopes.resend_notification(envelope.fetch('id'), 'signer-id') # { 'is_sent' => true, ... }
client.envelopes.add_document(envelope.fetch('id'), id: 'extra-document-id', signer_ids: ['signer-id'])
client.envelopes.remove_document(envelope.fetch('id'), 'extra-document-id') # cancels and removes that open document
archive = client.envelopes.download(envelope.fetch('id'), 'original') # ZIP bytes in envelope order
client.envelopes.cancel(envelope.fetch('id')) # [{ 'id' => ..., 'status' => ..., 'cancelled' => true }]
client.envelopes.delete(envelope.fetch('id')) # nil; closed envelopes only, documents remain
```

`collect` documents add positioned `entries` whose field signers exactly match `signer_ids`. Every envelope
signer must appear on a document. A certificate signer signs alone on each virtual document and is charged per
document; a biometric signer verifies once for the envelope. Preserve the creation idempotency key after an
ambiguous response. `max_total_credits` prevents creating or charging an envelope above the approved cost.

### Scheduled sends and document recipients

```ruby
scheduled = client.assignments.schedule(
  'document-id', { signers: [{ id: 'signer-id', sign_as: 'Witness' }], reminder: 'weekly', max_total_credits: 1 },
  send_at: (Time.now + 7200).iso8601
)
# => { 'id' => 'send-id', 'type' => 'assignment', 'document_ids' => ['document-id'],
#      'status' => 'pending', 'send_at' => '2026-12-01T12:00:00Z', 'assignment_id' => nil,
#      'envelope_id' => nil, 'failure_reason' => nil, 'created_at' => '2026-12-01T10:00:00Z',
#      'processed_at' => nil }
client.scheduled_sends.list(document_id: 'document-id', per_page: 20) # { data:, meta: }
client.scheduled_sends.cancel(scheduled.fetch('id')) # status: cancelled; no charge
# Or send a pending request immediately:
# client.scheduled_sends.send_now(scheduled.fetch('id')) # status: sent; assignment_id/envelope_id populated

client.envelopes.schedule(
  { name: 'Contract', signers: [{ id: 'signer-id' }],
    documents: [{ id: 'another-document-id', signer_ids: ['signer-id'] }] },
  send_at: (Time.now + 7200).to_i
) # ScheduledSend with type: envelope

client.documents.signer_capacities('document-id') # [{ 'signer_id' => 'signer-id', 'sign_as' => 'Witness' }]
client.documents.set_watchers('document-id', ['contact-id']) # Array<Signer>; [] clears all
client.documents.watchers('document-id') # Array<Signer>
client.documents.notification_history('document-id') # signer_id plus records with delivered_at/opened_at
client.envelopes.estimate_resend_cost('envelope-id', 'signer-id') # total, breakdown, credit_balance, has_sufficient_credits
```

Scheduling requires an active paid plan or contract. It creates no assignment, invitation or charge until delivery. `send_at` accepts Unix seconds or
ISO 8601 (no offset means UTC), one hour to 90 days ahead. Each document's deadline must be at least two hours
later. All schedule operations, including listing, need OAuth `documents:write`. Delivery uses the original
member's permissions and then-current balance, plan and price; preserve `max_total_credits` to bound charges.
The worker checks about every five minutes. A failed send records a reason and notifies the original member
(or active owners if they left). Send-now failures leave the request pending; cancel it to prevent a later attempt.
Only pending sends can be cancelled or sent now. Scheduling does not accept idempotency keys.

`sign_as` defaults to `Sign`; other exact values are in `AssignmentResource::SIGNER_CAPACITIES`. It records
the sender's statement on the certificate and is read separately, not from ordinary assignments or webhooks.
Watchers are up to ten workspace contacts with email, editable until the document ends. They receive a terminal
status email without a document link/file, independently of workspace notification policy. Delivery/open times
are nullable; an open is a hint, not proof a human read the invitation. Manual reminder estimates do not check
eligibility; manual reminders are limited to one per two minutes and ten per 24 hours, shared across an envelope's
documents. `reminder: 'daily'` or `'weekly'` schedules automatic email reminders on assignment, envelope or
scheduled-send creation: weekdays from 09:00 to 18:00 São Paulo time, at most five per signer. They are unavailable
on the Free plan. A signer stops them with `signers.stop_reminders`; manual reminders and the deadline notice remain.

### Embedded signing

Requires the account's Embed feature and the API key of an owner or organizer; third-party OAuth cannot create sessions.
Register exact allowed origins, then mark the signer `embedded: true` with Email or Whatsapp verification:

```ruby
origin = client.accounts.create_embed_origin('https://app.example.com')
# => { 'id' => 'origin-id', 'origin' => 'https://app.example.com', 'created_at' => '2026-11-11T12:00:00Z' }
client.accounts.list_embed_origins
client.accounts.update_embed_origin(origin.fetch('id'), 'https://sign.example.com')

assignment = client.assignments.create(
  'document-id', method: 'virtual',
  signers: [{ id: 'signer-id', verification_method: 'Email', notification_methods: ['Email'], embedded: true }]
)
session = client.assignments.create_embed_session('document-id', assignment.fetch('id'), 'signer-id')
# => { 'url' => 'https://app.assinafy.com.br/embed/session-token', 'expires_at' => '2026-11-11T12:05:00Z' }
# Pass session['url'] only to the intended signer's page and load it in an iframe.
client.accounts.delete_embed_origin(origin.fetch('id')) # nil; removes that embedding permission
```

Origins have no path, query, fragment or wildcard; HTTPS is required except HTTP localhost/127.0.0.1.
At most ten origins are allowed. Mint a fresh single-use URL for each frame display; it expires after five
minutes. Each signer of an assignment can have 30 sessions per hour; on `429`, wait `ApiError#retry_after`. `signing_urls` contains `url: nil, embedded: true` for embedded signers; invitations still deliver their
code. Follow the live [Embedded Signing Guide](https://api.assinafy.com.br/v1/docs) for the `assinafy:hello`
handshake and validate both `postMessage` origin and iframe window. Confirm completion through a webhook or
document read; frame events alone do not authorize application actions.

`assignments.exchange_embed_session(token, parent_origin:)` is the token-only operation used by the Assinafy
embed page. An ordinary integration loads the session URL; it does not exchange the token itself or expose the
returned signer access code. Resend the code through `assignments.resend_notification` from your backend.

### Contracts

```ruby
contract = client.contracts.update(
  'document-id',
  status: 'active', counterparty_name: 'Example Ltda', value: 120_000, currency: 'BRL',
  start_date: '2026-11-01', end_date: '2027-10-31', auto_renew: true,
  renewal_term_months: 12, notice_period_days: 30
)

client.contracts.get('document-id')
client.contracts.list(status: ['active'], ending_within_days: 30)
client.contracts.related('document-id')
client.contracts.related('document-id', expand: 'document') # also includes the parent document
client.contracts.renew('document-id', term: contract['term'], updated_at: contract['updated_at'])
client.contracts.terminate('document-id', reason: 'Ended by the parties')
```

`update` is partial and preserves explicit `nil` values as JSON `null`. Link an amendment document with
`parent_document_id` and `relation_type`. Reads require OAuth scope `documents:read`; writes require
`documents:write` and a plan with contract tracking. `get` and `related` return `nil` when no tracked terms exist.

### Signers (workspace CRUD)

```ruby
client.signers.create(full_name: 'Alice Silva', email: 'alice@example.com')
client.signers.create(full_name: 'Bob Costa',  phone: '+5500000000000')  # phone -> whatsapp_phone_number
client.signers.create(full_name: 'Carla Lima', email: 'carla@example.com', government_id: '00000000000')
client.signers.validate_create!(full_name: 'Alice Silva', email: 'alice@example.com')  # no request
client.signers.get('signer-id')
client.signers.list(search: 'alice', sort: '-updated_at', per_page: 50)  # returns { data:, meta: }
client.signers.update('signer-id', full_name: 'Alice S.', government_id: '00000000000')
client.signers.update('signer-id', email: 'new@example.com', cancel_previous_links: true)
client.signers.delete('signer-id')
client.signers.find_by_email('alice@example.com')   # case-insensitive; nil when no match
```

`signers.update` changes only supplied fields. Explicit `nil` or `''` clears email, WhatsApp number or
government ID; full_name cannot be cleared. Verified channels on unfinished requests cannot change, and changing
an unverified channel invalidates old invitation links. Certificate and biometric links open without a typed code and
keep working unless you send `cancel_previous_links: true`; then resend the notification to deliver the new link. A
signer who has already signed keeps their link. `confirm_data` only reads email, WhatsApp number and terms;
name/government-ID changes belong in workspace signer updates.

### Signers (self-service, signer-access-code)

Before verification the signer can choose the language for the signing page and future messages in this
workspace. Regional variants normalize to `en` or `pt-BR`. API messages can also follow the request's
`Accept-Language` header. Branch on the error code because message text can change.

```ruby
client.signers.set_language('en-US', signer_access_code: 'code') # => { 'language' => 'en' }
```

```ruby
client.signers.self_data(signer_access_code: 'code') # includes has_signature, has_initial, is_signature_reusable
client.signers.accept_terms(signer_access_code: 'code')
client.signers.stop_reminders(signer_access_code: 'code') # [] and idempotent; an envelope stops as a whole
client.signers.verify_email(verification_code: '123456', signer_access_code: 'code')
client.signers.confirm_data('document-id', { email: 'alice@example.com', has_accepted_terms: true }, signer_access_code: 'code')
client.signers.upload_signature(png_bytes, signer_access_code: 'code', type: 'signature', content_type: 'image/png')
client.signers.upload_signature(jpeg_bytes, signer_access_code: 'code', type: 'initial', content_type: 'image/jpeg')
client.signers.download_signature(signer_access_code: 'code', type: 'signature')
client.signers.theme(signer_access_code: 'code') # account_name, primary_color, secondary_color, logo
client.signers.download_logo(signer_access_code: 'code') # binary image; 404 when unset
```

### Assignments

```ruby
# Virtual (no positioned fields)
client.assignments.create(
  'document-id',
  method:         'virtual',
  signers:        [{ id: 'signer-1', verification_method: 'Email', notification_methods: ['Email'], step: 1 }],
  message:        'Please sign',
  expires_at:     '2099-12-31T23:59:00Z',
  copy_receivers: ['cc-signer-id'], # sent as copy_receiver_ids
  reminder:       'weekly'
)

# Collect (positioned fields)
client.assignments.create(
  'document-id',
  method:  'collect',
  signers: [{ id: 'signer-1' }],
  entries: [{ page_id: 'page-id', fields: [{ signer_id: 'signer-1', field_id: 'field-id',
                                             field_name: 'Job title', field_required: false, # this document only
                                             display_settings: { left: 100, top: 100, width: 240,
                                                                 height: 48, fontSize: 16 } }] }]
)

client.assignments.list                                       # GET /assignments (scoped to the account)
client.assignments.estimate_cost('document-id', signers: [{ verification_method: 'Whatsapp' }])
client.assignments.reset_expiration('document-id', 'assignment-id', '2099-12-31T23:59:00Z')
client.assignments.reset_expiration('document-id', 'assignment-id', nil) # clears the expiry
client.assignments.resend_notification('document-id', 'assignment-id', 'signer-id')
client.assignments.estimate_resend_cost('document-id', 'assignment-id', 'signer-id')
client.assignments.whatsapp_notifications('document-id', 'assignment-id')

# Signer perspective (signer-access-code authentication)
client.assignments.signer_document(signer_access_code: 'code', has_accepted_terms: true)
client.assignments.sign('document-id', 'assignment-id',
                        [{ item_id: 'i1', field_id: 'f1', page_id: 'p1', value: 'Alice' }],
                        signer_access_code: 'code')
client.assignments.decline('document-id', 'assignment-id', decline_reason: 'Clause 2', signer_access_code: 'code')
```

The `sign` body is the API's camelCase exception: the SDK maps `item_id`/`field_id`/`page_id` to
`itemId`/`fieldId`/`pageId` (camelCase input passes through). Assignment listing sends the camelCase `accountId`
query parameter.

#### Scroll confirmation

Pass `require_scroll_to_end: true` to assignment creation, scheduling or `upload_and_request_signatures`.
The requirement is fixed at creation. After verification, read the flag from the open signing page.

```ruby
view = client.assignments.signer_document(signer_access_code: code, expand: %w[envelope require_scroll_to_end])
# GET /sign?signer-access-code=code&expand=envelope,require_scroll_to_end
# The open document includes "require_scroll_to_end" and "envelope".
```

When required, keep the signing action disabled until the signer reaches the end. Bind the declaration to the
signing page's actual scroll state. For a virtual assignment after the signer has confirmed their data, use
`client.assignments.sign(document_id, assignment_id, [], signer_access_code: code, scrolled_to_end: reached_end)`.
A true value adds `?scrolled_to_end=true` alongside the access code. The body stays `[]` and the result is the
signer's assignment. With `signer_documents.sign_multiple` the declaration covers every listed document.
Omitting it where required returns `400 ScrollToEndRequired`. The certificate records the signer's declaration.

### Signer documents (multi-document workflows)

```ruby
client.signer_documents.current('signer-id', signer_access_code: 'code')
client.signer_documents.list('signer-id', { page: 1, per_page: 20 }, signer_access_code: 'code')
client.signer_documents.search('signer-id', 'contract', signer_access_code: 'code')
client.signer_documents.list_as_workspace('signer-id')                 # same route with your API key
client.signer_documents.search_as_workspace('signer-id', 'contract')
client.signer_documents.sign_multiple(%w[document-id-1 document-id-2], signer_access_code: 'code')
client.signer_documents.decline_multiple(%w[document-id-1 document-id-2], decline_reason: 'No', signer_access_code: 'code')
client.signer_documents.download('signer-id', 'document-id', signer_access_code: 'code') # original PDF only
client.signer_documents.send_certified_copy(signer_access_code: 'code', document_id: 'document-id')
# => { 'available' => true, 'notification_method' => 'Email', 'resends_left' => 2, 'sent_to' => 'a***@example.com' }
client.signer_documents.download_certified_copy(token) # binary PDF, token only
client.signer_documents.download_certified_copy(token, pades: true) # qualified PDF when available
client.signer_documents.resend_certified_copy(token) # delivery metadata as above
```

Both signer document lists and searches accept `status`, `method`, `envelope_id`, `search`, `sort`, `page` and
`per_page`. A status array matches any listed status. With workspace credentials, a `tags` array matches every
listed tag ID. The service ignores tags with a signer access code.

Check `is_readable` on each row returned by `signer_documents.list` with an access code. When false,
open that document's own signing link before requesting its data or files. A true value can include a
biometric check still in review. It does not confirm approval or override closed access.

Signer downloads require the access code and serve only `original`; use the workspace download API for other
artifacts. Certified copies are delivered by email or WhatsApp with their own download token.
Use the 64 lowercase hexadecimal characters from the link. Completion links last seven days and replacements
last 30 minutes. A missing PAdES version raises `ApiError` with status `404`. An expired token's
`302` is exposed as `ApiError`; the SDK does not follow it. For an envelope, pass `document_id` when selecting a
document or requesting its copy; `assignments.signer_document(expand: 'envelope', signer_access_code: 'code')`
includes the envelope's remaining documents.

### Templates

```ruby
client.templates.list(search: 'contract', status: 'Ready', tags: %w[tag-a tag-b], sort: '-updated_at', per_page: 25)
client.templates.list(expand: 'default_document_tags') # tags each new document gets
client.templates.get('template-id')
client.templates.create({ file_path: './contract.pdf' })   # multipart upload, up to 25 MB
client.templates.create({ buffer: pdf_bytes, file_name: 'contract.pdf' })
client.templates.update('template-id', name: 'Renamed template')
client.templates.delete('template-id')
client.templates.download_page('template-id', 'page-id')   # binary image bytes
```

`get`, `create`, `update`, `delete`, and `download_page` are supported by the deployed API beyond the OpenAPI
document. `create` requires a source file; the template name defaults to the file's name. Template generation
needs at least one entry per `Signer` role, using a distinct existing signer ID or an `email`/`name` pair;
`role_id` comes from the template's `roles`. Cost estimation requires `role_id` but can omit the signer ID.

### Tags

```ruby
client.tags.list(search: 'contract', expand: %w[in_use documents_count templates_count default_for_templates_count])
client.tags.create(name: 'Contracts', color: 'ff8800')  # a leading # is stripped before sending
client.tags.update('tag-id', name: 'Sales Contracts', color: nil)  # nil clears the color
client.tags.delete('tag-id')              # 409 TagInUse while a document or template has it
client.tags.delete('tag-id', force: true) # detaches from documents/templates first
```

Tag names allow up to 64 characters after trimming and collapsing whitespace, and are unique ignoring case and
accents. Reading `in_use` or
`documents_count` and deleting a tag require visibility of every team.

### Fields

A `choice` field needs 2–20 distinct options. Each allows up to 100 Windows-1252 characters without
surrounding spaces, control characters, angle brackets or HTML entities. Use `menu` (default) or `radio`
for `display`. Changing the options affects future assignments. For an existing assignment read
`item['field']['choices']` and submit the selected text exactly.

```ruby
plan = client.fields.create(type: 'choice', name: 'Plan', choices: %w[Monthly Annual], display: 'radio')
# POST body {"type":"choice","name":"Plan","choices":["Monthly","Annual"],"display":"radio"}
# => { 'resource' => 'field_definition', 'id' => 'field-id', 'name' => 'Plan', 'type' => 'choice',
#      'choices' => ['Monthly', 'Annual'], 'display' => 'radio', 'is_required' => true, 'is_active' => true }
client.fields.update(plan.fetch('id'), display: nil, is_required: false)
# PUT body {"display":null,"is_required":false}
# => the updated field with 'display' => 'menu' and 'is_required' => false
```

For `assignments.sign`, pass `true` or `false` for a checkbox. A required checkbox needs `true`.
Number fields accept numbers or strings. Optional items may omit `value` or send `nil` as JSON null.
The API validates each value against the field placed on that item.

```ruby
client.fields.types                                           # GET /field-types
client.fields.list(include_inactive: true, include_standard: false)
client.fields.create(type: 'text', name: 'Internal code', regex: '/[A-Z]{3}-[0-9]{4}/')
client.fields.get('field-id')
client.fields.update('field-id', name: 'Renamed')
client.fields.delete('field-id')

client.fields.validate('field-id', 'ABC-1234')                                    # workspace user
client.fields.validate('field-id', 'ABC-1234', signer_access_code: 'code')        # signer
client.fields.validate_multiple(
  [{ field_id: 'field-id-1', value: '1' }, { field_id: 'field-id-2', value: 'value@example.com' }],
  signer_access_code: 'code'
)
```

Single and batch field validation preserve explicit `nil` as JSON null. The API decides whether an empty value
is allowed by that field; a batch item must still contain its `value` key. Zero is a value.

### Webhooks

```ruby
client.webhooks.list_event_types                              # GET /webhooks/event-types
client.webhooks.list_endpoints                                # oldest first
client.webhooks.create_endpoint(url: 'https://example.com/webhooks/assinafy', email: 'ops@example.com',
                                events: %w[document_ready], signing_enabled: true)
client.webhooks.get_endpoint('webhook-endpoint-id')
client.webhooks.update_endpoint('webhook-endpoint-id', is_active: false)
client.webhooks.delete_endpoint('webhook-endpoint-id')       # => nil
client.webhooks.delete_endpoint_by_url(registered_url)         # => nil, 404 if absent
client.webhooks.endpoint_secret('webhook-endpoint-id')       # => { 'secret' => 'whsec_...' }
client.webhooks.rotate_endpoint_secret('webhook-endpoint-id')
client.webhooks.rotate_endpoint_secret('webhook-endpoint-id', keep_previous: true) # 24-hour overlap
client.webhooks.test_endpoint('webhook-endpoint-id') # one manual delivery; returns its dispatch entry

client.webhooks.list_dispatches(endpoint_id: 'webhook-endpoint-id', delivered: false, per_page: 50)
client.webhooks.retry_dispatch('dispatch-id')

# Subscription operations act on the account's oldest endpoint:
client.webhooks.get                                           # nil on 404
client.webhooks.register(url: 'https://example.com/webhooks/assinafy', email: 'ops@example.com',
                         events: %w[document_ready signer_signed_document])
client.webhooks.inactivate                                    # stop deliveries, keep the event set
```

`register` accepts only `url`, `email`, `events`, and `is_active`; other keys raise `ValidationError`. Use the
endpoint operations for names, signing, and several endpoints.

## Responses

Most JSON successes use a `{ "status": ..., "message": ..., "data": ... }` envelope. The SDK
returns the `data` payload (a Hash for single resources, an Array for collection bodies). For
documented no-data envelopes containing only `status`/`message`, it returns `nil`; deployed API
versions that add `data` are passed through. Binary endpoints (`download`, `thumbnail`,
`download_page`, `download_signature`) return raw bytes as an ASCII-8BIT `String`, and
delete-style endpoints return `nil`.

OAuth endpoints are the exception: `/oauth/token`, `/oauth/revoke`, `/oauth/userinfo`, and the `.well-known`
metadata documents answer with flat RFC 6749 / OIDC / RFC 8615 objects rather than the envelope, and the SDK
returns those bodies unchanged.

The [SDK API reference](API_REFERENCE.md) maps every API operation to its Ruby method and documents exact
authentication, parameters, request bodies, success responses, and every published schema property.

## Pagination

Most `*.list*` methods return `{ data: [...], meta: { ... } }` when the API includes pagination
headers. Ruby-style `per_page:` is transparently converted to the documented `per-page` query
parameter (values above the API's maximum are clamped server-side). Endpoints that send no pagination headers
(e.g. `accounts.list`) return `{ data: [...] }` without `meta`.

```ruby
result = client.documents.list(page: 2, per_page: 25)
result[:data] # => Array<Hash>
result[:meta] # => { current_page: 2, per_page: 25, total: 138, last_page: 6 }
```

## Errors

The SDK raises one of:

- `Assinafy::ValidationError` — caller-side input invalid (missing IDs, bad email, etc.), raised before any request.
- `Assinafy::ApiError` — the API returned a non-2xx status. Includes `status_code`, `message`, `error_name`,
  `error_code`, and `response_data`; on a `403`, `context[:www_authenticate]` names the scope an OAuth token is
  missing.
- `Assinafy::OAuthError` — an OAuth endpoint failed. Subclasses `ApiError`, and adds `error` and
  `error_description` from the flat RFC 6749 body.
- `Assinafy::NetworkError` — Faraday connection error, timeout, or TLS failure.
- `Assinafy::Error` — base class; other unexpected errors get wrapped here with the operation label.

All inherit a `#context` Hash with debugging metadata.

Use `ApiError#error_code` for actionable refusals such as `PlanRestricted`, `InsufficientScope`,
`ContractChanged`, or `CreditCeilingExceeded`. Field validation details remain in `response_data['errors']`,
an array of `{ 'field' => ..., 'code' => ..., 'message' => ... }`; localized messages are for display, not branching.
On `429`, wait `retry_after` seconds. The exception is `FreePlanEmailLimitExceeded`: the invitations exceed a whole
day's limit on the free plan, so send to fewer signers. `DocumentClosed` is also final.
