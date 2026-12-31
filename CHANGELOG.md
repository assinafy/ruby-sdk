# Changelog

All notable changes to the `assinafy` Ruby gem are documented here.

## [2.12.2] - 2026-12-31

### Fixed

- Send Array query values as comma-separated text, so `tags.list` and `templates.list` accept Arrays for `expand`,
  `status` and `tags`.
- Reject more than 1,000 tag names, messages over 65,535 bytes, workspace identity fields that are too long and embed
  parent origins over 255 characters before sending.

### Changed

- Document request locations in webhook events, role and hourly limits for embed sessions, reminders after a failed
  identity check, and connection limits for new OAuth applications.

## [2.12.1] - 2026-12-29

### Changed

- Document field values, stored field positions, artifact URLs and contract amendment terms by type in the API reference.
- Document that an assignment item's `signer` is `null` once the contact is deleted.
- Complete the response examples for envelopes, contract amendments and webhook deliveries.

## [2.12.0] - 2026-12-29

### Added

- Reuse an idempotency key when uploading a document or creating an account, team, signer, field or tag.
- Hide signers, and optionally their number, on assignments, envelopes, scheduled sends and template documents.
- Rename a collect field or change whether it is required for a single document.
- Cancel links already sent when replacing a signer's email or WhatsApp number with `cancel_previous_links`.
- Request tag usage counts with `documents.list_tags(expand:)`.
- Run the test suite on Ruby 4.1.

### Fixed

- Accept several contacts in one template role, and numbers or `true` as editor field values.
- Accept a template signer who is also the copy receiver.
- Include signing steps and embedded signers in template estimates.
- Estimate a collect assignment without field placements.
- Accept `signer_ids` beside an empty `signers` list, nil account colors and team visibility, and an empty tag color.
- Reject malformed download tokens when resending a certified copy, and names, messages, emails and webhook URLs that exceed
  the API's length limits, before sending.

## [2.11.0] - 2026-12-24

### Added

- Reuse an idempotency key when creating an assignment on the same document.
- Require a stored signature image for virtual signing on assignments, envelopes and template documents.
- Configure failed invitation email alerts for users and workspaces.
- Filter document lists and searches by multiple statuses and tag IDs.

### Fixed

- Reject overflowing field dimensions, oversized envelopes and invalid template document names before sending.
- Include empty webhook payload arrays in the published Ruby type signatures.
- Require Faraday 2.14.4 or later for JSON 3 responses and faraday-multipart 1.0.4 or later for uploads.

## [2.10.0] - 2026-12-22

### Added

- Request approval before signing and include approvers in assignment estimates.
- Read the participant's role, approve a document and hand off pending documents to a new recipient.
- Enable one-time handoff on assignments and envelopes, including scheduled sends.
- Preview and replace a pending signer with a workspace contact and limit invitation costs.

## [2.9.0] - 2026-12-18

### Added

- Read and update workspace retention, list and restore hidden documents, and keep individual documents.
- Configure personal email alerts for approaching and reaching the monthly document limit.
- Request `awaiting_certification` in document searches with a string or an array.

## [2.8.0] - 2026-12-17

### Added

- Move a template to a team or restore workspace visibility with `templates.set_team`.
- Invite a contact to sign an assignment in two capacities with one signature and one charge.
- Set a signing capacity for envelope signers and template roles.
- Require scroll confirmation on immediate or scheduled assignments and submit it for individual or batch signing.

### Fixed

- Preserve signer IDs, steps and embedded settings in assignment estimates and capacities in template estimates.
- Reject non-boolean workspace MFA settings before issuing an update.

## [2.7.0] - 2026-12-14

### Added

- Submit checkbox, number and choice values in collect assignments. Optional items accept null or omitted values.
- Configure choice fields with menu or radio display and reset their display with `nil`.
- Use Unix seconds for template deadlines and expiration resets, including numeric strings.

### Fixed

- Reject duplicate assignment contacts, invalid field options and overlong tag names before sending requests.
- Validate certified-copy download tokens for both PDF and PAdES links.

## [2.6.0] - 2026-12-12

### Added

- Manage teams, membership, document and envelope visibility, and the reach of existing member credentials.
- Read and update workspace identity. Select a team during upload, template generation or the signing workflow.
- Choose the signer’s language before verification. OAuth discovery includes `teams:read` and `teams:write`.
- Protect assigned documents from deletion with `unassigned_only: true`.

### Changed

- Collect assignments can infer signers from placed fields. Deadlines accept dates and timestamps without offsets,
  and assignment creation accepts Unix seconds.

### Fixed

- Count inferred collect signers once and omit creation-only fields from assignment and template estimates.
- Check for a government ID before uploading a document for certificate or biometric signing.

## [2.5.0] - 2026-12-08

### Added

- Assignments, envelopes, scheduled sends and `Client#upload_and_request_signatures` accept `reminder: 'daily'`
  or `'weekly'` for automatic email reminders.
- `SignerResource#stop_reminders` lets a signer stop automatic reminders with their signer access code.
- Document details, original downloads, thumbnails and page images accept signer access-code authentication.

### Changed

- Release checks validate the shipped RBS signatures and the published API contract before packaging.
- Development and CI use WebMock 4.x and `ruby/setup-ruby` 1.348.0.

### Fixed

- Assignment copy recipients use the API's `copy_receiver_ids` request property while the existing
  `copy_receivers:` Ruby option remains supported.
- Assignment cost estimates send only the fields accepted by the estimate endpoint.

## [2.4.1] - 2026-12-02

### Changed

- The API reference and pinned contract describe the current 147-operation v1 API.
- GitHub Actions use `ruby/setup-ruby` 1.345.0 and `configure-rubygems-credentials` 2.2.0.

## [2.4.0] - 2026-11-30

### Added

- `DocumentResource#cancel` stops a document that is out for signature or awaiting identity review and keeps it,
  with its files and history, as `rejected_by_user`.
- Document uploads accept DOC, DOCX and ODT files, which the API converts to PDF.
- Signature and initial images can be JPEG as well as PNG.
- `Client#upload_and_request_signatures` accepts each signer's `verification_method`, `notification_methods`,
  `step`, `sign_as` and `embedded`, plus `max_total_credits:`, and checks that every signer has the email or
  WhatsApp number its notification needs before anything is uploaded.
- `docs/GUIDE.md`, the end-to-end integration guide with the calls for every resource.
- CI validates the syntax of the shipped RBS signatures.

### Changed

- The default timeout is 60 seconds, so a signed page render that waits up to 30 seconds can answer in time.
- `OAuthResource#authorization_server_metadata` without a URL discovers the authorization server from the
  protected-resource metadata.
- `Assinafy::OAuth.authorization_url` requires at least one scope.
- `SignerDocumentResource#download` requires `signer_access_code:` and serves only the `original` artifact.
- `SignerResource#confirm_data` sends only the email, WhatsApp number and terms acceptance that the API reads.
- Tag colors are sent without a leading `#`.
- Account updates and notification-policy updates reject an empty body before a request.
- Page sizes are no longer capped locally; the API answers at most 50 rows a page.
- Programming errors raised while sending a request propagate unchanged instead of being wrapped in
  `Assinafy::Error`; transport and response-parsing failures are still wrapped.
- Cost documentation follows the plan-dependent prices and the `FreePlanEmailLimit` refusal.

### Removed

- `Client#auth` and `AuthResource`: login, password, two-factor, social-login and API-key operations.
  Authenticate with an API key or an OAuth client created in the Assinafy app; `token:` takes an OAuth access
  token.

### Fixed

- `ContractResource#get` and `#related` return `nil` only when the document has no contract terms; an unknown
  document raises `ApiError`.
- Contract `metadata` keys are sent exactly as given.
- `DocumentResource#wait_until_ready` treats `certificating` and `pending_identity_review` as ready.
- Document and signer-document searches keep a `search:` filter passed in parameters when no query is given.
- Assignment signers treat `embedded: nil` as omitted, and a collect page may carry no fields.
- Signer updates resolve the `phone` and `name` aliases once, so an explicit canonical value always wins.

## [2.3.0] - 2026-11-24

### Added

- Scheduled assignment and envelope creation, listing, cancellation and immediate delivery.
- Document watchers, signer capacities (`sign_as`), notification delivery/open history, and envelope reminder cost estimates.

### Fixed

- Virtual assignments can be signed with an empty item array; collect items can carry empty String values.
- Signer updates preserve explicit null or empty contact and government-ID fields so they can be cleared.
- Single and batch field validation preserve explicit null values for optional fields.

### Changed

- Development uses Ruby 4.0.10, including the latest Ruby security fixes.

## [2.2.0] - 2026-11-11

### Added

- Envelope creation, estimates, document management, reminders, activities and ZIP downloads through `client.envelopes`.
- Embedded signing origins and sessions, signer branding, and token-based certified-copy delivery and downloads.
- Account usage and notification policies, user push preferences, and webhook test deliveries.
- Credit ceilings for assignments, templates and envelopes; idempotency keys for template and envelope creation.
- Document and contract expansions, signed page renders, and `documents.activities_page` pagination metadata.
- Webhook secret rotation with a 24-hour overlap through `keep_previous: true`.

### Fixed

- Signer downloads require the signer access code and default to the original artifact.
- Template creation supports email-based signer references and returns its asynchronous processing state.
- Template copy receivers no longer interfere with signing-step validation.
- Collect fields, credit ceilings, OAuth revocation secrets and contract inputs reject invalid values locally.
- OAuth assignment listing can use the token's workspace without a separate account ID.
- Signer confirmation and verification return the documented response shapes.

## [2.1.1] - 2026-11-02

### Fixed

- Daily account and user statistics require a `YYYY-MM` month before a request is sent.
- Signer confirmation, field regex and tag color payloads reject malformed values before a request is sent.
- WhatsApp notification `sent_at` values are documented as ISO 8601 date-time strings.

## [2.1.0] - 2026-10-28

### Added

- `ContractResource` and `client.contracts` cover listing, reading, updating, relating, renewing and terminating
  the contract terms tracked on documents, including nullable fields and optimistic `updated_at` preconditions.
- User notification preferences support `ContractRenewalNotice`, `ContractExpiring`, `ContractExpired` and
  `ContractRenewed`.

### Changed

- New or changed webhook endpoint URLs must be absolute HTTPS URLs; invalid URLs raise `ValidationError` before a
  request.
- Contract, document, assignment, webhook and reminder-cost response fields reflect the current API contract.

## [2.0.1] - 2026-10-19

### Fixed

- Assignment creation and cost estimation reject `DigitalCertificate` signers unless the assignment method is
  `virtual`, before an unsignable collect assignment can invite the signer or consume credits. The local
  `ValidationError` exposes the stable code `digital_certificate_requires_virtual` in `errors[:code]`.

## [2.0.0] - 2026-10-16

### Added

- `IdDocumentFaceMatchBasic` biometric verification in assignments, cost estimates and template generation,
  paired with either Email or Whatsapp notifications.
- `SignerResource#identity_verification` and `#start_identity_verification` for hosted identity verification
  with explicit biometric-processing consent and signer-only authentication.
- `AssignmentResource#identity_review`, `#identity_review_image` and `#decide_identity_review` for account
  reviewers to inspect evidence and approve or reject a biometric identity review.
- `WebhookResource#list_endpoints(url:)` filters by exact URL, and `#delete_endpoint_by_url` removes the endpoint
  registered with that URL.

## [1.11.1] - 2026-10-12

### Added

- `Assinafy::ApiError#rate_limit` returns `{ limit:, remaining:, reset: }` from the `X-Rate-Limit-*` headers, and
  `#retry_after` returns the `Retry-After` seconds of a `429 Too Many Requests`.
- `SignerDocumentResource#list_as_workspace` and `#search_as_workspace` list and search a signer's documents with
  the workspace API key or token.

### Changed

- `DocumentResource#send_token` always sends `{ "channel": "email", "recipient": "<signer email>" }`, as the API
  requires, and returns `{ document, channel, recipient }`. `recipient:` (or the earlier `email:`) must be an email
  address; calls without a recipient, with a `whatsapp` channel, or with a phone number now raise
  `ValidationError`.
- `SignerDocumentResource#list` and `#search` require the signer access code and never send workspace
  credentials. Calls that relied on omitting the code to use the API key now raise `ValidationError`; switch them
  to `#list_as_workspace` / `#search_as_workspace`.
- `FieldResource#validate` and `#validate_multiple` raise `ValidationError` for an explicit `signer_access_code:
  nil` instead of falling back to workspace credentials. Omitting the keyword still uses workspace credentials.
- `AssignmentResource#estimate_cost` accepts payloads without `signers` or `entries`, which the API treats as
  optional.
- `DocumentResource#search` and `SignerDocumentResource#search` accept a `nil` search term and omit `search`.
- `FieldResource#create` sends an explicit `regex: nil` as JSON `null`.
- `DocumentResource#rename` rejects names longer than 255 characters before sending.

## 1.11.0

### Added

- Webhook endpoints: `WebhookResource#list_endpoints`, `#create_endpoint`, `#get_endpoint`, `#update_endpoint`,
  `#delete_endpoint`, `#endpoint_secret`, and `#rotate_endpoint_secret`. An account can have 1 endpoint, or up to 3
  on paid plans, each with its own URL, events, and signing setting. Secrets cannot be read or rotated by OAuth
  applications.
- `WebhookResource#list_dispatches` accepts an `endpoint_id` filter.
- `Assinafy::Support::WebhookVerifier#verify_delivery` verifies Assinafy's Standard Webhooks signatures
  (`webhook-id`, `webhook-timestamp`, `webhook-signature`) with the endpoint's `whsec_` secret and rejects
  timestamps more than 5 minutes off. It accepts Rails `request.headers`, a Rack env, or a plain Hash.
- Two-factor authentication: `AuthResource#verify_mfa` completes a login that answered with an `mfa_token`, and
  `#mfa_methods`, `#start_totp_enrollment`, `#confirm_totp_enrollment`, `#regenerate_recovery_codes`, and
  `#delete_mfa_method` manage authenticator methods and recovery codes.
- `SignerResource#create`, `#validate_create!`, and `Client#upload_and_request_signatures` send `government_id`,
  so a `DigitalCertificate` signer can be created in one call.

### Changed

- `WebhookResource#register`, `#get`, and `#inactivate` act on the account's oldest webhook endpoint, and
  `#register` rejects keys other than `url`, `email`, `events`, and `is_active`.
- `WebhookVerifier#verify` remains for receivers whose own gateway signs bodies with a hex HMAC-SHA256.
- `DocumentResource#upload` no longer takes a `name` option; the document is named after the uploaded file. Use
  `#rename` to change it.
- `DocumentResource#list` joins an Array `tags` filter into comma-separated tag IDs.
- `TemplateResource#create` enforces the 25 MB upload limit.
- `UserResource#stats` and `AccountResource#stats` validate `granularity` (`monthly` or `daily`) and `month`
  (`YYYY-MM`) before sending.
- `OAuthResource#authorization_server_metadata` accepts only absolute HTTPS URL overrides.
- `Configuration#base_url=` and `#timeout=` validate their values like the constructor. The `User-Agent` header
  is set on each request.
- `DigitalCertificate` is documented at 0.5 credits per signer on top of its notification (breakdown code
  `SignatureDigitalCertificate`), with verification and notification methods inferred from each other.
- The guides cover the complete flow in order, including the two-factor login, OAuth refresh under a
  per-connection lock, and a webhook receiver for Rails and Rack.

## 1.10.1

- Update the pinned Ruby setup action to support Ruby 4.0.7 in CI and release workflows.

## 1.10.0

- Support the RFC 8693 token-exchange grant for Assinafy-provisioned internal service clients.
- Validate OAuth grant parameters, PKCE challenges, authorization URLs, and token response shapes.
- Validate assignment deadlines, notification and verification method combinations, and signing steps before requests.
- Validate template role and signer IDs, distinct role assignments, and editor field payloads before document creation.
- Validate contact addresses, scalar payload fields, decline-reason lengths, and finite polling intervals consistently.
- Expand the document workflow guides, OAuth integration instructions, and API schema reference.
- Use Ruby 4.0.7 for the development and release toolchain.

## 1.9.0

- `OAuthResource#refresh`, and `#token` with the `refresh_token` grant, raise `Assinafy::Error` instead of
  returning a success whose `refresh_token` is missing, blank, or the one sent. The token sent may already be
  retired, so handle the error like `invalid_grant`.
- `OAuthResource` posts `/oauth/token` and `/oauth/revoke` bodies as `application/x-www-form-urlencoded`, as
  RFC 6749 and RFC 7009 define them. The API accepts this and JSON alike; no caller change is needed.
- Every `ApiError`, not only `OAuthError`, carries the `WWW-Authenticate` challenge in
  `context[:www_authenticate]`, including one raised for an error status inside a `2xx` envelope, so a `403` for
  a missing OAuth scope can be told apart from one for another workspace or role.
- `DocumentResource#verify` documents the nullable `agreement_code` field, the agreement code printed on the
  document certificate. `spec/fixtures/api_contract.json` tracks the current contract.
- `scripts/check_api_contract.rb` requires TLS 1.2 or newer.
- The OAuth guides cover refresh-token rotation (every refresh returns a new refresh token valid for 30 days and
  retires the old one): storing the new tokens and rebuilding the client, never resending a refresh token after
  an ambiguous failure, and revoking the refresh token currently stored on disconnect. They also cover checking
  `state` and `iss` against the values stored for each authorization attempt (each environment has its own issuer)
  and finding the connected workspace through `GET /accounts`.

## 1.8.1

- The SDK's own HTTPS client now requires TLS 1.2 or newer; TLS 1.0 and 1.1 are refused. Caller-supplied clients are unchanged.

## 1.8.0

- The OAuth scope catalog includes `webhooks:write` for configuring and deactivating a workspace webhook subscription.

## 1.7.0

- Require at least one signer on every assignment payload, not just `virtual` ones. The published
  contract marks `signers` as required only for `virtual`, but the API prices per signer in both
  modes and answers a signer-less body with
  `400 "Pelo menos um signatários precisa ser informado."` `build_payload` also dropped the
  `signers` key entirely when the list was empty, so a `collect` estimate could never be priced.
  Both `create` and `estimate_cost` now raise `ValidationError` locally instead of failing upstream.

## 1.6.0

### Added

- **OAuth 2.1 support.** An application can now act in a user's workspace with that user's
  permission, instead of authenticating as the workspace with an API key.

  `Assinafy::OAuth` covers the browser half of the authorization-code flow:
  `generate_code_verifier`, `code_challenge` (PKCE S256, matching the RFC 7636 Appendix B test
  vector), `generate_state`, and `authorization_url`. The authorization server accepts only
  `S256`, so the challenge is always derived for you.

  `client.oauth` covers the server half: `exchange_code`, `refresh`, `token`, `revoke`,
  `userinfo`, `protected_resource_metadata`, and `authorization_server_metadata`. These routes
  answer with flat RFC 6749 / OIDC objects rather than this API's `{status, data, message}`
  envelope, and the SDK returns them unchanged. `/oauth/token` and `/oauth/revoke` identify the
  client through `client_id` in the body, so the SDK strips `X-Api-Key`/`Authorization` from
  them — including on `authorization_server_metadata`, which reaches a different host.

  Pass the issued access token as `Assinafy::Client.new(token: ...)`.

- `Assinafy::OAuthError` (a subclass of `Assinafy::ApiError`, so existing `rescue` clauses keep
  working) exposes `error` and `error_description` separately, instead of flattening
  `invalid_grant` and its explanation into one message. On a `403` it carries the
  `WWW-Authenticate` challenge — which names the missing scope — in `context[:www_authenticate]`.

- `AssignmentResource::VERIFICATION_METHODS` and `NOTIFICATION_METHODS` publish the signer
  verification and notification enums: `Email` and `Whatsapp` one-time codes, and
  `DigitalCertificate` signing with the signer's own ICP-Brasil A1/A3 certificate.

### Changed

- `AssignmentResource.build_payload` validates a signer's `verification_method`,
  `notification_methods`, and `step` locally. The API's enums are closed and it reports an unknown
  value as a `422` only after the request has been sent — and after any signers created for that
  assignment already exist.

- `spec/fixtures/api_contract.json` tracks the upstream contract, including the four OAuth operations.

### Removed

- **Steep type checking.** `steep` is no longer a development dependency, so the CI and release
  workflows that ran `bundle exec steep check` would fail on any machine that installs from the
  current gemspec. Those steps, the `Steepfile`, and the `typecheck/` stubs that existed only to
  satisfy the checker are removed.

  `sig/assinafy.rbs` is unchanged and still ships in the gemspec's file list: consumers keep the
  published RBS signatures. In place of Steep, `spec/rbs_signature_spec.rb` asserts that every
  public resource, `Client`, and `Assinafy::OAuth` method has a declared signature, so a new
  method can no longer ship without one.

## 1.5.2

### Fixed

- `base_url` must now be an absolute `http`/`https` URL with a host. Other schemes, scheme-less
  hosts, and relative paths raise `Assinafy::ValidationError` at construction instead of sending
  credentials to them or surfacing a raw `URI::InvalidURIError`.
- `AssignmentResource.build_payload` now rejects a non-String `message` or `expires_at` and a
  `copy_receivers` value that is not an array of non-empty signer IDs, instead of forwarding them
  to the API verbatim.
- `Client#upload_and_request_signatures` validates the whole assignment body before uploading, so
  malformed `message`, `expires_at`, or `copy_receivers` values no longer leave an uploaded
  document and freshly created signers behind.

### Changed

- Authentication and API-key operations route through the shared resource request helpers used by
  every other resource.

## 1.5.1

### Added

- A complete document workflow in the README and an API reference covering all 89 published
  operations, five supported template operations, request bodies, success responses, errors,
  and all 39 published schemas.
- A weekly upstream contract check and packaged-gem installation smoke test.
- Published RBS signatures and Steep verification in CI and release checks.

### Fixed

- Every client and resource request now sends the exact versioned
  `Assinafy-Ruby-SDK/v1.5.1` User-Agent.
- Public and signer-authenticated operations no longer inherit workspace credentials.
- Collection and binary operations now reject malformed successful responses instead of
  silently returning misleading values.
- Document and template uploads validate safe filenames, non-empty PDF content, and document
  upload IDs before later writes.
- The high-level upload/signature workflow validates every signer before uploading and retains
  created resource IDs in error context for explicit cleanup.
- Request validation now rejects malformed signer fields, assignment items, tag IDs, field
  values, and signer-document identifiers before network calls.

### Changed

- Development and release verification use Ruby 4.0.6 while CI retains Ruby 3.2 compatibility
  and tests Ruby 3.3, 3.4, 4.0, and head.

## 1.5.0

### Added

- **`Resources::AccountResource`** (`client.accounts`): `list`, `create`, `get`, `update`,
  `delete` (with `force:`), `theme`, `stats`, and brand-logo `upload_logo`/`download_logo`/`delete_logo`.
- **`Resources::UserResource`** (`client.users`): `me`, `stats`, and notification-preference
  `GET`/`PUT` wrappers.
- `DocumentResource#search` (`GET /accounts/{account_id}/documents/search`) and
  `#rename` (`PATCH /documents/{document_id}`).
- `AssignmentResource#list` (`GET /assignments`; the account context is sent as the
  camelCase `accountId` query parameter, verified live).
- `SignerDocumentResource#search` (`GET /signers/{signer_id}/documents/search`).
- `AuthResource#link_social_login` (`POST /auth/link-social-login`).
- `SignerResource#upload_signature` accepts an optional `reuse:` flag.
- An opt-in live integration suite (`spec/integration/`, gated by `ASSINAFY_LIVE=1`)
  that drives representative workflows against a live workspace and self-cleans.
- A `.github/dependabot.yml` (bundler + github-actions) so dependency advisories are
  caught automatically.

### Fixed

- `SignerResource#accept_terms` and `#verify_email` now send `signer-access-code` as
  the documented query parameter (the `signerAccessCode` security scheme is `in: query`),
  consistent with every other signer-authenticated endpoint.
- `TemplateResource#create` now performs the required `multipart/form-data` file
  upload. The previous JSON body was rejected by the API (HTTP 400) and never worked.
  Its signature is now `create(source, options = {}, account_id_override = nil)`.
- `SignerDocumentResource#download` makes `signer_access_code:` optional — the endpoint
  is public (`security: []`), so only the document/artifact IDs are required.
- Document search wrappers send the documented `search` query key; downloads accept the
  documented `pades` artifact; signer updates preserve `government_id`.
- `faraday` dependency floor raised to `>= 2.14.3` (CVE-2026-54297, DoS via deeply
  nested query params).

### Removed

- `WebhookResource#delete`. There is no `DELETE /webhooks/subscriptions` route — it
  returns HTTP 404 (verified live). Use `#inactivate` to stop deliveries.

### Documentation

- Corrected YARD payloads verified against live responses: `confirm_data` (body is
  `full_name`/`email`/`government_id`; returns the signer object), `upload_signature`
  (handles documented no-data responses), `FieldResource#update` (accepts only `name`/`regex`/`is_active`),
  webhook dispatch shape (ISO-8601 `created_at` + `updated_at`), and template `create`.
- README updated for the new resources and behaviors, plus live-test instructions.

## 1.4.0

This release aligned the SDK with the live Assinafy v1 API and the published
documentation at <https://api.assinafy.com.br/v1/docs>.

### Added

- `Resources::TemplateResource#delete` (`DELETE /accounts/{account_id}/templates/{template_id}`)
  and `#download_page` (`GET /accounts/{account_id}/templates/{template_id}/pages/{page_id}/download`)
  — both verified against the live API.
- `Support::WebhookVerifier#event_payload`, `#event_object`, and `#event_subject`,
  matching the real delivery envelope (top-level `payload`/`object`/`subject` keys).
- `ApiError#error_name` and `ApiError#error_code` expose the API's `name`/`code`
  error fields; `ApiError.from_response` now also falls back to `name` for the message.
- YARD `@example` blocks with full request **and** response payloads on every public
  method, sourced from the live API and the docs.
- Behavioral coverage: `spec/api_coverage_spec.rb` now also fails CI when a public
  endpoint wrapper is missing a matrix row, and asserts documented aliases still
  resolve to their canonical methods. Behavioral WebMock specs cover the remaining
  methods and `Client#upload_and_request_signatures`.

### Fixed

- `AssignmentResource#reset_expiration` now sends `expires_at` verbatim, so an
  explicit `nil` is serialized as JSON `null` ("no expiration") instead of being
  dropped from the body (the field is required by the API). Verified live.
- `Support::WebhookVerifier#event_data`/`#event_type` corrected to the real envelope:
  `event_type` reads `event` (the fabricated `type` fallback was removed), and
  `event_data` is deprecated in favor of `#event_payload`/`#event_object`.
- `DocumentResource#send_token` validates `recipient`/`channel` before the request.
- `SignerResource#find_by_email` now paginates through all result pages instead of
  relying on a single oversized page (the API clamps `per-page` to its own maximum of 50).
- `Client#upload_and_request_signatures` raises a clear `ApiError` if a created
  signer comes back without an ID, rather than building an assignment with `nil` IDs.
- `TagResource#update` rejects an empty payload or a blank name before issuing a no-op PUT.

### Changed

- **Minimum Ruby is now 3.2** (3.0 and 3.1 are end-of-life). CI tests 3.2, 3.3, 3.4,
  4.0, and head. `.ruby-version` is committed (3.4.8) and drives the lint, security, and release jobs.
- `SignerDocumentResource#list` accepts an optional `signer_access_code:` (the endpoint
  also supports workspace `X-Api-Key` auth); the class auth documentation was corrected.
- CI gained a `concurrency` group to cancel superseded runs.

## 1.3.1

### Added

- `Client#tags` and `Resources::TagResource` for the documented workspace tag
  endpoints.
- Document tag helpers on `Resources::DocumentResource`: `list_tags`,
  `replace_tags`, `append_tags`, and `detach_tag`.

### Fixed

- Assignment signer payloads now preserve the documented `step` field for
  sequential signing.

## 1.3.0

### Added

- YARD documentation for every public method on `Client`, `Configuration`,
  every `Resources::*` class, `Support::WebhookVerifier`, and the SDK's
  error hierarchy.
- `spec/api_coverage_spec.rb` — an explicit, version-controlled matrix that
  asserts every documented endpoint at
  https://api.assinafy.com.br/v1/docs has a corresponding SDK method.

### Fixed

- `AssignmentResource#sign` now translates snake_case keys (`item_id`,
  `field_id`, `page_id`, `value`) to the camelCase keys (`itemId`, `fieldId`,
  `pageId`, `value`) that the `POST /documents/{documentId}/assignments/{assignmentId}`
  endpoint expects — the only place the API deviates from snake_case.
  Already-camelCase input is passed through unchanged.

### Changed

- README expanded with one runnable example per resource matching the
  documented Assinafy v1 surface area.

## 1.2.0

### Changed

- Consolidated HTTP error handling in `BaseResource` behind a single private
  `request` helper used by `call`, `call_void`, `call_binary`, `call_list`,
  and `call_optional`.
- Pagination metadata extraction in `BaseResource` is now driven by a
  declarative header → key mapping.
- `Client.from_config` now delegates to `Configuration.from_hash`. A new
  `Client.from_hash` alias is exposed for symmetry with `Configuration`.
- `Client#upload_and_request_signatures` no longer duplicates the signer
  payload normalization logic — it relies on `SignerResource#create`.
- `NullLogger` now responds to the full Ruby `Logger` severity surface.
- Minimum Ruby is now 3.0 (matching the CI matrix).

### Removed

- Undocumented `expiration` field from `AssignmentResource.build_payload`
  — only `expires_at` is documented in the public API.

### Fixed

- Documented `signer-access-code` and pagination handling are now consistent
  across every resource.

### Release

- Added a tag-triggered release workflow that publishes to both GitHub
  Packages (`rubygems.pkg.github.com/assinafy`) and RubyGems.org. The verify
  job blocks publishing when the git tag does not match `Assinafy::VERSION`.
