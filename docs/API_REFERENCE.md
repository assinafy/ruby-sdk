# Assinafy Ruby SDK API Reference

> Contract source: Assinafy API v1 OpenAPI 3.1.0, retrieved 2026-12-29 from
> `https://api.assinafy.com.br/v1/docs/openapi.json` (134 paths, 175 operations, 77 schemas).
> `scripts/check_api_contract.rb` validates contract compatibility weekly. The four Authentication operations
> (login and password management) are intentionally not wrapped: integrations
> authenticate with an API key or an OAuth client created in the Assinafy app.

This is the SDK-facing contract reference. Paths below are wire paths; Ruby methods return the unwrapped
`data` member for Assinafy response envelopes, pagination helpers return `{ data:, meta: }`, binary methods
return bytes, and documented no-data operations return `nil`.

Required parameters and object properties are marked with `*`. The authentication column lists the SDK
credentials supported by each published operation. OAuth entries show the scopes for third-party applications.
A signer access code always travels separately from workspace credentials.

## Authentication and safety

- `X-Api-Key` is the recommended server-side credential. A bearer token is an OAuth 2.1 access token. If both an API key and a token are configured, the current SDK sends only `X-Api-Key`;
  prefer configuring exactly one credential.
- OAuth 2.1 authenticates an application acting *in a user's workspace with that user's permission*, as opposed
  to `X-Api-Key`, which authenticates the workspace directly. The flow is authorization-code with
  mandatory PKCE `S256`; `Assinafy::OAuth` builds the verifier, challenge, `state`, and authorization URL, and
  `client.oauth` covers the token lifecycle. A token is scoped to one workspace and carries only the scopes the
  user approved, and it never reaches billing, account lifecycle, credential management, or admin surfaces
  regardless of scope. A missing scope answers `403` with a `WWW-Authenticate` challenge naming it, which the
  SDK exposes as `ApiError#context[:www_authenticate]` on every resource: reconnect with that scope added rather
  than retrying. Store the `code_verifier`, `state`, and expected issuer with each authorization attempt — the
  issuer of the authorization server it uses (`https://auth.assinafy.com.br` by default; a configured server
  publishes its own in its discovery metadata). Check `state` and `iss` against those stored values on
  the callback before anything else, including an `error=` return, and keep refresh tokens out of logs.
- Signer-facing operations use the `signer-access-code` query parameter where shown. Never log, commit,
  or place API keys, bearer tokens, signer codes, or real recipient addresses in examples or fixtures.
- Webhook endpoint signing secrets (`whsec_...`) are readable only with an API key.
  OAuth applications with `webhooks:write` can rotate secrets and must store the returned value. Treat them like API keys. Verify every delivery with
  `WebhookVerifier#verify_delivery` against the raw request body.
- HTTP connections require TLS 1.2 or newer and use Ruby/Faraday TLS verification and the host system trust store;
  the SDK does not pin the upstream TLS certificate.
- `DocumentResource#verify` reports Assinafy upstream verification data. It does not independently validate a PDF
  signature, certificate chain, OCSP/CRL status, or legal validity. The API artifact name `certificated` is not an
  additional local guarantee.

## API operations

| Method | Path | Ruby SDK method | Authentication | Parameters | Request body | Success wire response |
| --- | --- | --- | --- | --- | --- | --- |
| GET | `/v1/accounts/{accountId}` | `AccountResource#get` | `X-Api-Key` or OAuth (`account:read`) | path `accountId*`: string<br>query `expand`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Account`](#account) } |
| PUT | `/v1/accounts/{accountId}` | `AccountResource#update` | `X-Api-Key` | path `accountId*`: string | required; `application/json` object { `name`: string (max length: 255); `primary_color`: string or null; `secondary_color`: string or null; `notification_sender_type`: string (`"User"`, `"Account"`); `require_mfa`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Account`](#account) } |
| DELETE | `/v1/accounts/{accountId}` | `AccountResource#delete` | `X-Api-Key` | path `accountId*`: string | optional; `application/json` object { `force`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| GET | `/v1/accounts/{accountId}/theme` | `AccountResource#theme` | `X-Api-Key` or OAuth (`account:read`) | path `accountId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`AccountTheme`](#accounttheme) } |
| GET | `/v1/accounts/{accountId}/usage` | `AccountResource#usage` | `X-Api-Key` | path `accountId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`AccountUsage`](#accountusage) } |
| GET | `/v1/accounts/{accountId}/logo` | `AccountResource#download_logo` | `X-Api-Key` or OAuth (`account:read`) | path `accountId*`: string | None | `200` `image/*` string (format: binary) |
| POST | `/v1/accounts/{accountId}/logo` | `AccountResource#upload_logo` | `X-Api-Key` | path `accountId*`: string | required; `multipart/form-data` object { `file*`: string (format: binary) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `mime_type*`: string or null; `version*`: integer; `updated_at*`: string or null (format: date-time) } } |
| DELETE | `/v1/accounts/{accountId}/logo` | `AccountResource#delete_logo` | `X-Api-Key` | path `accountId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| GET | `/v1/accounts` | `AccountResource#list` | `X-Api-Key` or OAuth (no scope required) | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Account`](#account)> } |
| POST | `/v1/accounts` | `AccountResource#create` | `X-Api-Key` | header `Idempotency-Key`: string | required; `application/json` object { `name*`: string (max length: 255); `primary_color`: string or null; `secondary_color`: string or null; `notification_sender_type`: string (`"User"`, `"Account"`) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Account`](#account) } |
| GET | `/v1/documents/{documentId}/activities` | `DocumentResource#activities` | `X-Api-Key` or OAuth (`documents:read`) | path `documentId*`: string<br>query `sort`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`DocumentActivity`](#documentactivity)> } |
| GET | `/v1/assignments` | `AssignmentResource#list` | `X-Api-Key` or OAuth (`documents:read`) | query `accountId`: string<br>query `sort`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Assignment`](#assignment)> } |
| POST | `/v1/documents/{documentId}/assignments` | `AssignmentResource#create` | `X-Api-Key` or OAuth (`documents:write`) | path `documentId*`: string<br>header `Idempotency-Key`: string | required; `application/json` object { `allow_handoff`: boolean or null; `approvers`: Array<object { `id*`: string; `verification_method`: string (`"Email"`, `"Whatsapp"`) }>; `method`: string (`"virtual"`, `"collect"`); `signers`: Array<object { `id*`: string; `verification_method`: string (`"Email"`, `"Whatsapp"`, `"DigitalCertificate"`, `"IdDocumentFaceMatchBasic"`); `notification_methods`: Array<string (`"Email"`, `"Whatsapp"`)> (max items: 1); `embedded`: boolean; `step`: integer (min: 1); `sign_as`: string or null (`"Sign"`, `"Approve"`, `"Acknowledge"`, `"Party"`, `"Witness"`, `"Intervening"`, `"Receipt"`, `"IssuerEndorserGuarantor"`, `"IssuerEndorserGuarantorSurety"`, `"Surety"`, `"PartySurety"`, `"JointDebtor"`, `"PartyJointDebtor"`, `"ContractingParty"`, `"ContractedParty"`, `"Landlord"`, `"Tenant"`, `"Buyer"`, `"Seller"`, `"AttorneyInFact"`, `"LegalRepresentative"`, `"Employer"`, `"Employee"`) }>; `signer_ids`: Array<string>; `entries`: Array<object { `page_id*`: string; `fields*`: Array<object { `signer_id*`: string; `field_id*`: string; `display_settings*`: [`DisplaySettings`](#displaysettings); `field_name`: string or null (max length: 255); `field_required`: boolean or null; `sign_as`: string (`"Sign"`, `"Approve"`, `"Acknowledge"`, `"Party"`, `"Witness"`, `"Intervening"`, `"Receipt"`, `"IssuerEndorserGuarantor"`, `"IssuerEndorserGuarantorSurety"`, `"Surety"`, `"PartySurety"`, `"JointDebtor"`, `"PartyJointDebtor"`, `"ContractingParty"`, `"ContractedParty"`, `"Landlord"`, `"Tenant"`, `"Buyer"`, `"Seller"`, `"AttorneyInFact"`, `"LegalRepresentative"`, `"Employer"`, `"Employee"`) }> }>; `message`: string; `expires_at`: string or integer or null; `copy_receiver_ids`: Array<string>; `reminder`: string or null (`"daily"`, `"weekly"`); `require_scroll_to_end`: boolean or null; `require_signature_image`: boolean or null; `hide_signers`: boolean or null; `hide_signer_count`: boolean or null; `max_total_credits`: number or null (min: 0) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Assignment`](#assignment) } |
| POST | `/v1/documents/{documentId}/assignments/estimate-cost` | `AssignmentResource#estimate_cost` | `X-Api-Key` or OAuth (`documents:write`) | path `documentId*`: string | required; `application/json` object { `allow_handoff`: boolean or null; `approvers`: Array<object { `id*`: string; `verification_method`: string (`"Email"`, `"Whatsapp"`) }>; `hide_signers`: boolean or null; `hide_signer_count`: boolean or null; `method`: string (`"virtual"`, `"collect"`); `signers*`: Array<object { `verification_method`: string (`"Email"`, `"Whatsapp"`, `"DigitalCertificate"`, `"IdDocumentFaceMatchBasic"`); `sign_as`: string or null (`"Sign"`, `"Approve"`, `"Acknowledge"`, `"Party"`, `"Witness"`, `"Intervening"`, `"Receipt"`, `"IssuerEndorserGuarantor"`, `"IssuerEndorserGuarantorSurety"`, `"Surety"`, `"PartySurety"`, `"JointDebtor"`, `"PartyJointDebtor"`, `"ContractingParty"`, `"ContractedParty"`, `"Landlord"`, `"Tenant"`, `"Buyer"`, `"Seller"`, `"AttorneyInFact"`, `"LegalRepresentative"`, `"Employer"`, `"Employee"`); `step`: integer (min: 1); `embedded`: boolean; `id`: string; `notification_methods`: Array<string (`"Email"`, `"Whatsapp"`)> (max items: 1) }> (min items: 1); `entries`: Array<object { `page_id`: string; `fields`: Array<object { `signer_id`: string; `field_id`: string; `display_settings`: [`DisplaySettings`](#displaysettings); `field_name`: string or null (max length: 255); `field_required`: boolean or null; `sign_as`: string }> }> } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`CostEstimate`](#costestimate) } |
| PUT | `/v1/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/resend` | `AssignmentResource#resend_notification` | `X-Api-Key` or OAuth (`documents:write`) | path `documentId*`: string<br>path `assignmentId*`: string<br>path `signerId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `is_sent`: boolean; `document_id`: string; `signer_id`: string } } |
| POST | `/v1/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/estimate-resend-cost` | `AssignmentResource#estimate_resend_cost` | `X-Api-Key` or OAuth (`documents:write`) | path `documentId*`: string<br>path `assignmentId*`: string<br>path `signerId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`ResendCostEstimate`](#resendcostestimate) } |
| PUT | `/v1/documents/{documentId}/assignments/{assignmentId}/reset-expiration` | `AssignmentResource#reset_expiration` | `X-Api-Key` or OAuth (`documents:write`) | path `documentId*`: string<br>path `assignmentId*`: string | required; `application/json` object { `expires_at*`: string or integer or null } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Assignment`](#assignment) } |
| GET | `/v1/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/identity-verification` | `AssignmentResource#identity_review` | `X-Api-Key` or OAuth (`documents:read`) | path `documentId*`: string<br>path `assignmentId*`: string<br>path `signerId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`SignerIdentityReview`](#signeridentityreview) } |
| GET | `/v1/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/identity-verification/images/{name}` | `AssignmentResource#identity_review_image` | `X-Api-Key` | path `documentId*`: string<br>path `assignmentId*`: string<br>path `signerId*`: string<br>path `name*`: string (`"document_front"`, `"document_back"`, `"document_pdf"`, `"face"`) | None | `200` `image/jpeg` string (format: binary); `image/png` string (format: binary); `application/pdf` string (format: binary) |
| POST | `/v1/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/identity-verification/review` | `AssignmentResource#decide_identity_review` | `X-Api-Key` | path `documentId*`: string<br>path `assignmentId*`: string<br>path `signerId*`: string | required; `application/json` object { `decision*`: string (`"Approved"`, `"Rejected"`); `note`: string or null (max length: 2000) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`SignerIdentityReview`](#signeridentityreview) } |
| GET | `/v1/documents/{documentId}/signer-capacities` | `DocumentResource#signer_capacities` | `X-Api-Key` or OAuth (`documents:read`) | path `documentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<object { `signer_id*`: string; `sign_as*`: string (`"Sign"`, `"Approve"`, `"Acknowledge"`, `"Party"`, `"Witness"`, `"Intervening"`, `"Receipt"`, `"IssuerEndorserGuarantor"`, `"IssuerEndorserGuarantorSurety"`, `"Surety"`, `"PartySurety"`, `"JointDebtor"`, `"PartyJointDebtor"`, `"ContractingParty"`, `"ContractedParty"`, `"Landlord"`, `"Tenant"`, `"Buyer"`, `"Seller"`, `"AttorneyInFact"`, `"LegalRepresentative"`, `"Employer"`, `"Employee"`) }> } |
| GET | `/v1/accounts/{accountId}/customer` | `AccountResource#identity` | `X-Api-Key` | path `accountId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`AccountIdentity`](#accountidentity) } |
| PUT | `/v1/accounts/{accountId}/customer` | `AccountResource#update_identity` | `X-Api-Key` | path `accountId*`: string | required; `application/json` object { `name`: string (max length: 255); `taxpayer_id`: string; `phone_number`: string (max length: 32); `email`: string (format: email); `municipal_inscription`: string (max length: 64); `state_inscription`: string (max length: 64); `company`: string (max length: 255); `address`: object { `line1`: string (max length: 255); `line2`: string (max length: 255); `house_number`: string (max length: 32); `neighborhood`: string (max length: 128); `city`: string (max length: 128); `state`: string (max length: 2); `postal_code`: string (max length: 16) } } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`AccountIdentity`](#accountidentity) } |
| GET | `/v1/accounts/{accountId}/contracts` | `ContractResource#list` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>query `status`: Array<string (`"draft"`, `"active"`, `"expired"`, `"terminated"`)><br>query `counterparty`: string<br>query `search`: string<br>query `end_date_from`: string (format: date)<br>query `end_date_to`: string (format: date)<br>query `ending_within_days`: integer (min: 0) (max: 3650)<br>query `external_system`: string<br>query `external_id`: string<br>query `sort`: string<br>query `expand`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`DocumentContract`](#documentcontract)> } |
| GET | `/v1/accounts/{accountId}/documents/{documentId}/contract` | `ContractResource#get` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>path `documentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentContract`](#documentcontract) or [`DocumentContractAmendment`](#documentcontractamendment) } |
| PUT | `/v1/accounts/{accountId}/documents/{documentId}/contract` | `ContractResource#update` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `documentId*`: string | required; `application/json` [`DocumentContractInput`](#documentcontractinput) | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentContract`](#documentcontract) or [`DocumentContractAmendment`](#documentcontractamendment) } |
| GET | `/v1/accounts/{accountId}/documents/{documentId}/contract/related` | `ContractResource#related` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>path `documentId*`: string<br>query `expand`: string (`"document"`) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentContract`](#documentcontract) } |
| POST | `/v1/accounts/{accountId}/documents/{documentId}/contract/renew` | `ContractResource#renew` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `documentId*`: string | optional; `application/json` object { `end_date`: string or null (format: date); `value`: number or null (min: 0) (max: 9999999999999.99); `term`: integer (min: 1); `updated_at`: string or null (format: date-time) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentContract`](#documentcontract) } |
| POST | `/v1/accounts/{accountId}/documents/{documentId}/contract/terminate` | `ContractResource#terminate` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `documentId*`: string | optional; `application/json` object { `reason`: string or null (max length: 500); `updated_at`: string or null (format: date-time) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentContract`](#documentcontract) } |
| GET | `/v1/accounts/{accountId}/documents` | `DocumentResource#list` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>query `status`: string<br>query `envelope_id`: string<br>query `method`: string (`"virtual"`, `"collect"`)<br>query `search`: string<br>query `tags`: string<br>query `sort`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Document`](#document)> } |
| POST | `/v1/accounts/{accountId}/documents` | `DocumentResource#upload` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>header `Idempotency-Key`: string | required; `multipart/form-data` object { `file*`: string (format: binary); `team_id`: string } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Document`](#document) } |
| GET | `/v1/accounts/{accountId}/documents/search` | `DocumentResource#search` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>query `expand`: string (`"awaiting_certification"`)<br>query `search`: string<br>query `status`: string<br>query `envelope_id`: string<br>query `method`: string (`"virtual"`, `"collect"`)<br>query `tags`: string<br>query `sort`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Document`](#document)> } |
| GET | `/v1/documents/statuses` | `DocumentResource#statuses` | `X-Api-Key` or OAuth (`documents:read`) | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`DocumentStatus`](#documentstatus)> } |
| GET | `/v1/documents/{documentId}` | `DocumentResource#details` | `X-Api-Key` or OAuth (`documents:read`) or signer access code | path `documentId*`: string<br>query `expand`: Array<string (`"envelope_id"`, `"envelope"`)> | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Document`](#document) } |
| DELETE | `/v1/documents/{documentId}` | `DocumentResource#delete` | `X-Api-Key` or OAuth (`documents:write`) | path `documentId*`: string<br>query `unassigned_only`: boolean | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| PATCH | `/v1/documents/{documentId}` | `DocumentResource#rename` | `X-Api-Key` or OAuth (`documents:write`) | path `documentId*`: string | required; `application/json` object { `name*`: string (max length: 255) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Document`](#document) } |
| PUT | `/v1/documents/{documentId}/cancel` | `DocumentResource#cancel` | `X-Api-Key` or OAuth (`documents:write`) | path `documentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Document`](#document) } |
| GET | `/v1/documents/{documentId}/download/{artifactName}` | `DocumentResource#download` | `X-Api-Key` or OAuth (`documents:read`) or signer access code | path `documentId*`: string<br>path `artifactName*`: string (`"original"`, `"certificated"`, `"certificate-page"`, `"pades"`, `"bundle"`) | None | `200` `application/pdf` string (format: binary); `application/zip` string (format: binary) |
| GET | `/v1/documents/{documentSignatureHash}/verify` | `DocumentResource#verify` | Public | path `documentSignatureHash*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentVerification`](#documentverification) } |
| PUT | `/v1/documents/{documentId}/team` | `DocumentResource#set_team` | `X-Api-Key` or OAuth (`documents:write`) | path `documentId*`: string | required; `application/json` object { `team_id*`: string or null } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Document`](#document) } |
| GET | `/v1/accounts/{accountId}/document-retention` | `AccountResource#document_retention` | `X-Api-Key` | path `accountId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentRetentionSetting`](#documentretentionsetting) } |
| PUT | `/v1/accounts/{accountId}/document-retention` | `AccountResource#update_document_retention` | `X-Api-Key` | path `accountId*`: string | required; `application/json` [`DocumentRetentionSetting`](#documentretentionsetting) | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentRetentionSetting`](#documentretentionsetting) } |
| GET | `/v1/documents/{documentId}/retention` | `DocumentResource#retention` | `X-Api-Key` | path `documentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentRetention`](#documentretention) } |
| PUT | `/v1/documents/{documentId}/retention/keep` | `DocumentResource#keep` | `X-Api-Key` | path `documentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentRetention`](#documentretention) } |
| GET | `/v1/accounts/{accountId}/document-retention/hidden` | `AccountResource#hidden_documents` | `X-Api-Key` | path `accountId*`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 100) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`HiddenDocument`](#hiddendocument)> } |
| PUT | `/v1/accounts/{accountId}/document-retention/hidden/{documentId}/restore` | `AccountResource#restore_hidden_document` | `X-Api-Key` | path `accountId*`: string<br>path `documentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentRetention`](#documentretention) } |
| GET | `/v1/accounts/{accountId}/documents/{documentId}/tags` | `DocumentResource#list_tags` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>path `documentId*`: string<br>query `expand`: Array<string (`"in_use"`, `"documents_count"`, `"templates_count"`, `"default_for_templates_count"`)> | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Tag`](#tag)> } |
| PUT | `/v1/accounts/{accountId}/documents/{documentId}/tags` | `DocumentResource#replace_tags` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `documentId*`: string | required; `application/json` object { `tags`: Array<string> } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Tag`](#tag)> } |
| POST | `/v1/accounts/{accountId}/documents/{documentId}/tags` | `DocumentResource#append_tags` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `documentId*`: string | required; `application/json` object { `tags`: Array<string> } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Tag`](#tag)> } |
| DELETE | `/v1/accounts/{accountId}/documents/{documentId}/tags/{tagId}` | `DocumentResource#detach_tag` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `documentId*`: string<br>path `tagId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `detached`: boolean } } |
| GET | `/v1/documents/{documentId}/watchers` | `DocumentResource#watchers` | `X-Api-Key` | path `documentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Signer`](#signer)> } |
| PUT | `/v1/documents/{documentId}/watchers` | `DocumentResource#set_watchers` | `X-Api-Key` | path `documentId*`: string | required; `application/json` object { `watcher_ids*`: Array<string (min length: 1)> (max items: 10) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Signer`](#signer)> } |
| GET | `/v1/accounts/{accountId}/embed-origins` | `AccountResource#list_embed_origins` | `X-Api-Key` | path `accountId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`EmbedOrigin`](#embedorigin)> } |
| POST | `/v1/accounts/{accountId}/embed-origins` | `AccountResource#create_embed_origin` | `X-Api-Key` | path `accountId*`: string | required; `application/json` object { `origin*`: string } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`EmbedOrigin`](#embedorigin) } |
| PUT | `/v1/accounts/{accountId}/embed-origins/{originId}` | `AccountResource#update_embed_origin` | `X-Api-Key` | path `accountId*`: string<br>path `originId*`: string | required; `application/json` object { `origin*`: string } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`EmbedOrigin`](#embedorigin) } |
| DELETE | `/v1/accounts/{accountId}/embed-origins/{originId}` | `AccountResource#delete_embed_origin` | `X-Api-Key` | path `accountId*`: string<br>path `originId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| POST | `/v1/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/embed-sessions` | `AssignmentResource#create_embed_session` | `X-Api-Key` | path `documentId*`: string<br>path `assignmentId*`: string<br>path `signerId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`EmbedSession`](#embedsession) } |
| POST | `/v1/embed/sessions/{token}/exchange` | `AssignmentResource#exchange_embed_session` | Session token | path `token*`: string | optional; `application/json` object { `parent_origin`: string } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`EmbedSessionExchange`](#embedsessionexchange) } |
| GET | `/v1/accounts/{accountId}/envelopes` | `EnvelopeResource#list` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50)<br>query `search`: string<br>query `status`: string (`"open"`, `"closed"`) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`DocumentEnvelope`](#documentenvelope)> } |
| POST | `/v1/accounts/{accountId}/envelopes` | `EnvelopeResource#create` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>header `Idempotency-Key`: string | required; `application/json` [`EnvelopeCreateRequest`](#envelopecreaterequest) | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentEnvelope`](#documentenvelope) } |
| POST | `/v1/accounts/{accountId}/envelopes/estimate-cost` | `EnvelopeResource#estimate_cost` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string | required; `application/json` [`EnvelopeCreateRequest`](#envelopecreaterequest) | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`CostEstimate`](#costestimate) } |
| GET | `/v1/accounts/{accountId}/envelopes/{envelopeId}` | `EnvelopeResource#get` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>path `envelopeId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentEnvelope`](#documentenvelope) } |
| DELETE | `/v1/accounts/{accountId}/envelopes/{envelopeId}` | `EnvelopeResource#delete` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `envelopeId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| PATCH | `/v1/accounts/{accountId}/envelopes/{envelopeId}` | `EnvelopeResource#update` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `envelopeId*`: string | required; `application/json` object { `name`: string (min length: 1) (max length: 255); `message`: string or null; `document_ids`: Array<string> (min items: 1) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentEnvelope`](#documentenvelope) } |
| GET | `/v1/accounts/{accountId}/envelopes/{envelopeId}/activities` | `EnvelopeResource#activities` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>path `envelopeId*`: string<br>query `sort`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`EnvelopeActivity`](#envelopeactivity)> } |
| GET | `/v1/accounts/{accountId}/envelopes/{envelopeId}/download/{artifactName}` | `EnvelopeResource#download` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>path `envelopeId*`: string<br>path `artifactName*`: string (`"original"`, `"certificated"`, `"certificate-page"`, `"pades"`, `"bundle"`) | None | `200` `application/zip` string (format: binary) |
| PUT | `/v1/accounts/{accountId}/envelopes/{envelopeId}/cancel` | `EnvelopeResource#cancel` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `envelopeId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<object { `id*`: string; `status*`: string; `cancelled*`: boolean }> } |
| PUT | `/v1/accounts/{accountId}/envelopes/{envelopeId}/signers/{signerId}/resend` | `EnvelopeResource#resend_notification` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `envelopeId*`: string<br>path `signerId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `is_sent*`: boolean; `envelope_id*`: string; `signer_id*`: string } } |
| POST | `/v1/accounts/{accountId}/envelopes/{envelopeId}/signers/{signerId}/estimate-resend-cost` | `EnvelopeResource#estimate_resend_cost` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `envelopeId*`: string<br>path `signerId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`ResendCostEstimate`](#resendcostestimate) } |
| POST | `/v1/accounts/{accountId}/envelopes/{envelopeId}/documents` | `EnvelopeResource#add_document` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `envelopeId*`: string | required; `application/json` [`EnvelopeDocumentRequest`](#envelopedocumentrequest) plus object { `max_total_credits`: number or null (min: 0) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentEnvelope`](#documentenvelope) } |
| DELETE | `/v1/accounts/{accountId}/envelopes/{envelopeId}/documents/{documentId}` | `EnvelopeResource#remove_document` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `envelopeId*`: string<br>path `documentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentEnvelope`](#documentenvelope) } |
| PUT | `/v1/accounts/{accountId}/envelopes/{envelopeId}/team` | `EnvelopeResource#set_team` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `envelopeId*`: string | required; `application/json` object { `team_id*`: string or null } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`DocumentEnvelope`](#documentenvelope) } |
| GET | `/v1/accounts/{accountId}/fields` | `FieldResource#list` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>query `include_inactive`: boolean<br>query `include_standard`: boolean | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Field`](#field)> } |
| POST | `/v1/accounts/{accountId}/fields` | `FieldResource#create` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>header `Idempotency-Key`: string | required; `application/json` object { `name*`: string; `type*`: string; `choices`: Array<string>; `display`: string or null (`"menu"`, `"radio"`); `regex`: string or null; `is_required`: boolean; `is_active`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Field`](#field) } |
| GET | `/v1/accounts/{accountId}/fields/{fieldId}` | `FieldResource#get` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>path `fieldId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Field`](#field) } |
| PUT | `/v1/accounts/{accountId}/fields/{fieldId}` | `FieldResource#update` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `fieldId*`: string | required; `application/json` object { `name`: string; `type`: string; `is_required`: boolean; `choices`: Array<string>; `display`: string or null (`"menu"`, `"radio"`); `regex`: string or null; `is_active`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Field`](#field) } |
| DELETE | `/v1/accounts/{accountId}/fields/{fieldId}` | `FieldResource#delete` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `fieldId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| POST | `/v1/accounts/{accountId}/fields/{fieldId}/validate` | `FieldResource#validate` | `X-Api-Key` or OAuth (`documents:write`) or signer access code | path `accountId*`: string<br>path `fieldId*`: string | required; `application/json` object { `value*`: [`FieldValue`](#fieldvalue) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`FieldValidation`](#fieldvalidation) } |
| POST | `/v1/accounts/{accountId}/fields/validate-multiple` | `FieldResource#validate_multiple` | `X-Api-Key` or OAuth (`documents:write`) or signer access code | path `accountId*`: string | required; `application/json` Array<object { `field_id*`: string; `value*`: [`FieldValue`](#fieldvalue) }> | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`FieldValidationResult`](#fieldvalidationresult)> } |
| GET | `/v1/field-types` | `FieldResource#types` | `X-Api-Key` or OAuth (`documents:read`) | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`FieldType`](#fieldtype)> } |
| GET | `/v1/documents/{documentId}/notification-history` | `DocumentResource#notification_history` | `X-Api-Key` or OAuth (`documents:read`) | path `documentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<object { `signer_id*`: string; `notification_history*`: Array<[`NotificationHistoryEntry`](#notificationhistoryentry) plus object { `delivered_at`: string or null (format: date-time); `opened_at`: string or null (format: date-time) }> }> } |
| GET | `/v1/accounts/{accountId}/notification-policy` | `AccountResource#notification_policy` | `X-Api-Key` | path `accountId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`NotificationPolicy`](#notificationpolicy) } |
| PUT | `/v1/accounts/{accountId}/notification-policy` | `AccountResource#update_notification_policy` | `X-Api-Key` | path `accountId*`: string | required; `application/json` object { `events`: [`NotificationPolicyEvents`](#notificationpolicyevents); `owners_receive_all`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`NotificationPolicy`](#notificationpolicy) } |
| GET | `/v1/users/self/notification-preferences` | `UserResource#notification_preferences` | `X-Api-Key` | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`NotificationPreferences`](#notificationpreferences) } |
| PUT | `/v1/users/self/notification-preferences` | `UserResource#update_notification_preferences` | `X-Api-Key` | None | required; `application/json` [`NotificationPreferences`](#notificationpreferences) | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`NotificationPreferences`](#notificationpreferences) } |
| POST | `/v1/oauth/token` | `OAuthResource#token` | Public | None | required; `application/x-www-form-urlencoded` [`OAuthTokenRequest`](#oauthtokenrequest); `application/json` [`OAuthTokenRequest`](#oauthtokenrequest) | `200` `application/json` object { `access_token`: string; `issued_token_type`: string; `token_type`: string; `expires_in`: integer; `refresh_token`: string or null; `scope`: string; `id_token`: string or null } |
| POST | `/v1/oauth/revoke` | `OAuthResource#revoke` | Public | None | required; `application/x-www-form-urlencoded` [`OAuthRevokeRequest`](#oauthrevokerequest); `application/json` [`OAuthRevokeRequest`](#oauthrevokerequest) | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| GET | `/v1/oauth/userinfo` | `OAuthResource#userinfo` | OAuth bearer token (`openid`) | None | None | `200` `application/json` object { `sub`: string; `name`: string or null; `email`: string or null (format: email); `email_verified`: boolean or null } |
| GET | `/v1/documents/{documentId}/thumbnail` | `DocumentResource#thumbnail` | `X-Api-Key` or OAuth (`documents:read`) or signer access code | path `documentId*`: string<br>query `artifact`: string | None | `200` `image/*` string (format: binary) |
| GET | `/v1/documents/{documentId}/pages/{pageId}/download` | `DocumentResource#download_page` | `X-Api-Key` or OAuth (`documents:read`) or signer access code | path `documentId*`: string<br>path `pageId*`: string<br>query `artifact`: string | None | `200` `image/*` string (format: binary) |
| GET | `/v1/public/documents/{documentId}` | `DocumentResource#public_info` | Public | path `documentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`PublicDocument`](#publicdocument) } |
| PUT | `/v1/public/documents/{documentId}/send-token` | `DocumentResource#send_token` | Public | path `documentId*`: string | required; `application/json` object { `channel*`: string (`"email"`); `recipient*`: string } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `document`: [`PublicDocument`](#publicdocument); `channel`: string; `recipient`: string } } |
| GET | `/v1/users/self/push-preferences` | `UserResource#push_preferences` | `X-Api-Key` | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`PushPreferences`](#pushpreferences) } |
| PUT | `/v1/users/self/push-preferences` | `UserResource#update_push_preferences` | `X-Api-Key` | None | required; `application/json` [`PushPreferences`](#pushpreferences) | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`PushPreferences`](#pushpreferences) } |
| POST | `/v1/documents/{documentId}/scheduled-sends` | `AssignmentResource#schedule` | `X-Api-Key` or OAuth (`documents:write`) | path `documentId*`: string | required; `application/json` object { `send_at*`: string (format: date-time) or integer; `method`: string (`"virtual"`, `"collect"`); `signers*`: Array<object { `id`: string; `step`: integer (min: 1) }>; `require_scroll_to_end`: boolean or null; `require_signature_image`: boolean or null; `hide_signers`: boolean or null; `hide_signer_count`: boolean or null; `expires_at`: string (format: date-time) or integer or null }; additional values: any | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`ScheduledSend`](#scheduledsend) } |
| GET | `/v1/accounts/{accountId}/scheduled-sends` | `ScheduledSendResource#list` | `X-Api-Key` or OAuth (`documents:read` + `documents:write`) | path `accountId*`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50)<br>query `document_id`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`ScheduledSend`](#scheduledsend)> } |
| POST | `/v1/accounts/{accountId}/scheduled-sends` | `EnvelopeResource#schedule` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string | required; `application/json` [`EnvelopeCreateRequest`](#envelopecreaterequest) plus object { `send_at*`: string (format: date-time) or integer } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`ScheduledSend`](#scheduledsend) } |
| PUT | `/v1/accounts/{accountId}/scheduled-sends/{scheduledSendId}/cancel` | `ScheduledSendResource#cancel` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `scheduledSendId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`ScheduledSend`](#scheduledsend) } |
| PUT | `/v1/accounts/{accountId}/scheduled-sends/{scheduledSendId}/send` | `ScheduledSendResource#send_now` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `scheduledSendId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`ScheduledSend`](#scheduledsend) } |
| GET | `/v1/accounts/{accountId}/signers` | `SignerResource#list` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>query `search`: string<br>query `sort`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Signer`](#signer)> } |
| POST | `/v1/accounts/{accountId}/signers` | `SignerResource#create` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>header `Idempotency-Key`: string | required; `application/json` object { `full_name*`: string (max length: 255); `email`: string or null (format: email) (max length: 254); `whatsapp_phone_number`: string or null (max length: 255); `government_id`: string or null } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Signer`](#signer) } |
| GET | `/v1/accounts/{accountId}/signers/{signerId}` | `SignerResource#get` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>path `signerId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Signer`](#signer) } |
| PUT | `/v1/accounts/{accountId}/signers/{signerId}` | `SignerResource#update` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `signerId*`: string | required; `application/json` object { `full_name`: string (max length: 255); `email`: string or null (format: email) (max length: 254); `whatsapp_phone_number`: string or null (max length: 255); `government_id`: string or null; `cancel_previous_links`: boolean or null } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Signer`](#signer) } |
| DELETE | `/v1/accounts/{accountId}/signers/{signerId}` | `SignerResource#delete` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `signerId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| GET | `/v1/signers/self` | `SignerResource#self_data` | signer access code | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`SignerSelf`](#signerself) } |
| GET | `/v1/sign/theme` | `SignerResource#theme` | signer access code | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`AccountTheme`](#accounttheme) } |
| GET | `/v1/sign/logo` | `SignerResource#download_logo` | signer access code | None | None | `200` `image/*` string (format: binary) |
| GET | `/v1/signers/identity-verification` | `SignerResource#identity_verification` | signer access code | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `can_start`: boolean; `status`: string or null; `url`: string or null; `expires_at`: string or null (format: date-time); `completed_at`: string or null (format: date-time) } } |
| POST | `/v1/signers/identity-verification` | `SignerResource#start_identity_verification` | signer access code | None | required; `application/json` object { `consent*`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `id`: string; `url`: string; `expires_at`: string or null (format: date-time) } } |
| GET | `/v1/signers/{signerId}/document` | `SignerDocumentResource#current` | signer access code | path `signerId*`: string<br>query `expand`: Array<string (`"envelope"`)> | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`SigningDocument`](#signingdocument) } |
| GET | `/v1/sign` | `AssignmentResource#signer_document` | signer access code | query `has_accepted_terms`: boolean<br>query `expand`: Array<string (`"envelope"`, `"require_scroll_to_end"`)><br>query `document_id`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`SigningDocument`](#signingdocument) } |
| POST | `/v1/documents/{documentId}/assignments/{assignmentId}` | `AssignmentResource#sign` | signer access code | path `documentId*`: string<br>path `assignmentId*`: string<br>query `scrolled_to_end`: boolean | required; `application/json` Array<object { `itemId*`: string; `fieldId*`: string; `pageId*`: string; `value`: string or null or number or boolean }> | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Assignment`](#assignment) } |
| PUT | `/v1/documents/{documentId}/assignments/{assignmentId}/reject` | `AssignmentResource#decline` | signer access code | path `documentId*`: string<br>path `assignmentId*`: string | required; `application/json` object { `decline_reason*`: string (max length: 2000) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| PUT | `/v1/signers/documents/sign-multiple` | `SignerDocumentResource#sign_multiple` | signer access code | query `scrolled_to_end`: boolean | required; `application/json` object { `document_ids*`: Array<string> } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| PUT | `/v1/signers/documents/decline-multiple` | `SignerDocumentResource#decline_multiple` | signer access code | None | required; `application/json` object { `document_ids*`: Array<string>; `decline_reason*`: string (max length: 2000) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| POST | `/v1/verify` | `SignerResource#verify_email` | signer access code | None | required; `application/json` object { `verification-code*`: string } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| PUT | `/v1/documents/{documentId}/signers/confirm-data` | `SignerResource#confirm_data` | signer access code | path `documentId*`: string | required; `application/json` object { `email`: string (format: email); `whatsapp_phone_number`: string; `has_accepted_terms`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| PUT | `/v1/signers/accept-terms` | `SignerResource#accept_terms` | signer access code | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `full_name*`: string; `email*`: string or null (format: email); `has_accepted_terms*`: boolean } } |
| PUT | `/v1/signers/language` | `SignerResource#set_language` | signer access code | None | required; `application/json` object { `language*`: string (`"pt-BR"`, `"en"`) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `language*`: string (`"pt-BR"`, `"en"`) } } |
| PUT | `/v1/signers/stop-reminders` | `SignerResource#stop_reminders` | signer access code | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| POST | `/v1/signature` | `SignerResource#upload_signature` | signer access code | query `type`: string (max length: 180)<br>query `reuse`: boolean | required; `image/png` string (format: binary); `image/jpeg` string (format: binary) | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| GET | `/v1/signature/{signatureType}` | `SignerResource#download_signature` | signer access code | path `signatureType*`: string | None | `200` `image/*` string (format: binary) |
| GET | `/v1/signers/{signerId}/documents` | `SignerDocumentResource#list` | `X-Api-Key`, bearer token or signer access code | path `signerId*`: string<br>query `status`: string<br>query `method`: string (`"virtual"`, `"collect"`)<br>query `envelope_id`: string<br>query `search`: string<br>query `tags`: string<br>query `sort`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Document`](#document) plus object { `is_readable`: boolean }> } |
| GET | `/v1/signers/{signerId}/documents/search` | `SignerDocumentResource#search` | `X-Api-Key`, bearer token or signer access code | path `signerId*`: string<br>query `status`: string<br>query `method`: string (`"virtual"`, `"collect"`)<br>query `envelope_id`: string<br>query `search`: string<br>query `tags`: string<br>query `sort`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Document`](#document)> } |
| GET | `/v1/signers/{signerId}/documents/{documentId}/download/{artifactName}` | `SignerDocumentResource#download` | signer access code | path `signerId*`: string<br>path `documentId*`: string<br>path `artifactName*`: string (`"original"`) | None | `200` `application/pdf` string (format: binary) |
| POST | `/v1/sign/certified-copy` | `SignerDocumentResource#send_certified_copy` | signer access code | None | optional; `application/json` object { `document_id`: string } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `available`: boolean; `notification_method`: string (`"Email"`, `"Whatsapp"`); `resends_left`: integer or null; `sent_to`: string } } |
| GET | `/v1/signers/downloads/{token}` | `SignerDocumentResource#download_certified_copy` | Download token | path `token*`: string (pattern: `^[a-f0-9]{64}$`) | None | `200` `application/pdf` string (format: binary) |
| GET | `/v1/signers/downloads/{token}/pades` | `SignerDocumentResource#download_certified_copy` | Download token | path `token*`: string (pattern: `^[a-f0-9]{64}$`) | None | `200` `application/pdf` string (format: binary) |
| POST | `/v1/signers/downloads/{token}/resend` | `SignerDocumentResource#resend_certified_copy` | Download token | path `token*`: string (pattern: `^[a-f0-9]{64}$`) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `available`: boolean; `notification_method`: string (`"Email"`, `"Whatsapp"`); `resends_left`: integer or null; `sent_to`: string } } |
| GET | `/v1/signers/workflow` | `SignerResource#workflow` | signer access code | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `role*`: string (`"signer"`, `"approver"`); `handoff*`: [`SignerReplacementPreview`](#signerreplacementpreview) or null } } |
| POST | `/v1/signers/handoff` | `SignerResource#handoff` | signer access code | None | required; `application/json` object { `document_ids*`: Array<string>; `full_name*`: string (max length: 255); `reason*`: string (max length: 255); `email`: string (max length: 255); `whatsapp_phone_number`: string } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| POST | `/v1/signers/approve` | `SignerResource#approve` | signer access code | None | optional; `application/json` object { `scrolled_to_end`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| GET | `/v1/documents/{documentId}/signers/{signerId}/replacement` | `AssignmentResource#replacement_preview` | `X-Api-Key` or bearer token | path `documentId*`: string<br>path `signerId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`SignerReplacementPreview`](#signerreplacementpreview) } |
| POST | `/v1/documents/{documentId}/signers/{signerId}/replacement` | `AssignmentResource#replace_signer` | `X-Api-Key` or bearer token | path `documentId*`: string<br>path `signerId*`: string | required; `application/json` object { `document_ids*`: Array<string>; `signer_id*`: string; `reason*`: string (max length: 255); `max_total_credits`: number or null (min: 0) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| GET | `/v1/accounts/{accountId}/stats` | `AccountResource#stats` | `X-Api-Key` or OAuth (`account:read`) | path `accountId*`: string<br>query `granularity`: string (`"monthly"`, `"daily"`)<br>query `month`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`DocumentStatsRow`](#documentstatsrow)> } |
| GET | `/v1/users/self/stats` | `UserResource#stats` | `X-Api-Key` | query `granularity`: string (`"monthly"`, `"daily"`)<br>query `month`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`DocumentStatsRow`](#documentstatsrow)> } |
| GET | `/v1/accounts/{accountId}/tags` | `TagResource#list` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>query `search`: string<br>query `expand`: Array<string (`"in_use"`, `"documents_count"`, `"templates_count"`, `"default_for_templates_count"`)><br>query `sort`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Tag`](#tag)> } |
| POST | `/v1/accounts/{accountId}/tags` | `TagResource#create` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>header `Idempotency-Key`: string | required; `application/json` object { `name*`: string; `color`: string or null } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Tag`](#tag) } |
| PUT | `/v1/accounts/{accountId}/tags/{tagId}` | `TagResource#update` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `tagId*`: string | required; `application/json` object { `name`: string; `color`: string or null } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Tag`](#tag) } |
| DELETE | `/v1/accounts/{accountId}/tags/{tagId}` | `TagResource#delete` | `X-Api-Key` or OAuth (`documents:write`) | path `accountId*`: string<br>path `tagId*`: string<br>query `force`: boolean | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `deleted`: boolean } } |
| GET | `/v1/accounts/{accountId}/teams` | `TeamResource#list` | `X-Api-Key` or OAuth (`teams:read`) | path `accountId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Team`](#team)> } |
| POST | `/v1/accounts/{accountId}/teams` | `TeamResource#create` | `X-Api-Key` or OAuth (`teams:write`) | path `accountId*`: string<br>header `Idempotency-Key`: string | required; `application/json` object { `name*`: string (max length: 64); `visibility`: string or null (`"team"`, `"sender"`) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Team`](#team) } |
| PUT | `/v1/accounts/{accountId}/teams/{teamId}` | `TeamResource#update` | `X-Api-Key` or OAuth (`teams:write`) | path `accountId*`: string<br>path `teamId*`: string | required; `application/json` object { `name`: string (max length: 64); `visibility`: string (`"team"`, `"sender"`) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Team`](#team) } |
| DELETE | `/v1/accounts/{accountId}/teams/{teamId}` | `TeamResource#delete` | `X-Api-Key` or OAuth (`teams:write`) | path `accountId*`: string<br>path `teamId*`: string<br>query `team_id`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `deleted`: boolean } } |
| PUT | `/v1/accounts/{accountId}/teams/{teamId}/move` | `TeamResource#move` | `X-Api-Key` or OAuth (`teams:write`) | path `accountId*`: string<br>path `teamId*`: string | required; `application/json` object { `team_id*`: string or null } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `documents`: integer; `envelopes`: integer; `templates`: integer } } |
| POST | `/v1/accounts/{accountId}/teams/{teamId}/members` | `TeamResource#add_members` | `X-Api-Key` or OAuth (`teams:write`) | path `accountId*`: string<br>path `teamId*`: string | required; `application/json` object { `user_ids*`: Array<string> (min items: 1) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: object { `team`: [`Team`](#team); `credentials`: Array<[`TeamCredentialReach`](#teamcredentialreach)> } } |
| DELETE | `/v1/accounts/{accountId}/teams/{teamId}/members/{userId}` | `TeamResource#remove_member` | `X-Api-Key` or OAuth (`teams:write`) | path `accountId*`: string<br>path `teamId*`: string<br>path `userId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Team`](#team) } |
| GET | `/v1/accounts/{accountId}/members/{userId}/credentials` | `AccountResource#member_credentials` | `X-Api-Key` | path `accountId*`: string<br>path `userId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`TeamCredentialReach`](#teamcredentialreach) } |
| PUT | `/v1/accounts/{accountId}/members/{userId}/credentials` | `AccountResource#update_member_credentials` | `X-Api-Key` | path `accountId*`: string<br>path `userId*`: string | required; `application/json` object { `api_key`: boolean; `oauth_grants`: object; additional values: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`TeamCredentialReach`](#teamcredentialreach) } |
| GET | `/v1/accounts/{accountId}/templates` | `TemplateResource#list` | `X-Api-Key` or OAuth (`templates:read`) | path `accountId*`: string<br>query `search`: string<br>query `status`: string<br>query `tags`: string<br>query `sort`: string<br>query `page`: integer (min: 1)<br>query `per-page`: integer (min: 1) (max: 50)<br>query `expand`: string (`"default_document_tags"`) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`Template`](#template)> } |
| PUT | `/v1/accounts/{accountId}/templates/{templateId}/team` | `TemplateResource#set_team` | `X-Api-Key` or OAuth (`templates:write`) | path `accountId*`: string<br>path `templateId*`: string | required; `application/json` object { `team_id*`: string or null } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Template`](#template) } |
| POST | `/v1/accounts/{accountId}/templates/{templateId}/documents` | `DocumentResource#create_from_template` | `X-Api-Key` or OAuth (`templates:write`) | path `accountId*`: string<br>path `templateId*`: string<br>header `Idempotency-Key`: string | required; `application/json` object { `signers*`: Array<object { `role_id*`: string; `id`: string; `email`: string; `name`: string; `whatsapp_phone_number`: string; `verification_method`: string (`"Email"`, `"Whatsapp"`, `"DigitalCertificate"`, `"IdDocumentFaceMatchBasic"`); `notification_methods`: Array<string (`"Email"`, `"Whatsapp"`)> (max items: 1); `embedded`: boolean; `step`: integer (min: 1); `sign_as`: string or null (`"Sign"`, `"Approve"`, `"Acknowledge"`, `"Party"`, `"Witness"`, `"Intervening"`, `"Receipt"`, `"IssuerEndorserGuarantor"`, `"IssuerEndorserGuarantorSurety"`, `"Surety"`, `"PartySurety"`, `"JointDebtor"`, `"PartyJointDebtor"`, `"ContractingParty"`, `"ContractedParty"`, `"Landlord"`, `"Tenant"`, `"Buyer"`, `"Seller"`, `"AttorneyInFact"`, `"LegalRepresentative"`, `"Employer"`, `"Employee"`) }>; `editor_fields`: Array<object { `field_id*`: string; `value*`: string (min length: 1) or number or boolean (`true`) }>; `name`: string or null (max length: 255); `message`: string or null; `expires_at`: string or integer or null; `tags`: Array<string>; `team_id`: string or null; `require_signature_image`: boolean or null; `hide_signers`: boolean or null; `hide_signer_count`: boolean or null; `max_total_credits`: number or null (min: 0) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`Document`](#document) } |
| POST | `/v1/accounts/{accountId}/templates/{templateId}/documents/estimate-cost` | `DocumentResource#estimate_cost_from_template` | `X-Api-Key` or OAuth (`templates:write`) | path `accountId*`: string<br>path `templateId*`: string | required; `application/json` object { `require_signature_image`: boolean or null; `tags`: Array<string>; `team_id`: string or null; `hide_signers`: boolean or null; `hide_signer_count`: boolean or null; `signers*`: Array<object { `role_id*`: string; `email`: string; `name`: string; `whatsapp_phone_number`: string; `verification_method`: string (`"Email"`, `"Whatsapp"`, `"DigitalCertificate"`, `"IdDocumentFaceMatchBasic"`); `notification_methods`: Array<string (`"Email"`, `"Whatsapp"`)> (max items: 1); `sign_as`: string or null (`"Sign"`, `"Approve"`, `"Acknowledge"`, `"Party"`, `"Witness"`, `"Intervening"`, `"Receipt"`, `"IssuerEndorserGuarantor"`, `"IssuerEndorserGuarantorSurety"`, `"Surety"`, `"PartySurety"`, `"JointDebtor"`, `"PartyJointDebtor"`, `"ContractingParty"`, `"ContractedParty"`, `"Landlord"`, `"Tenant"`, `"Buyer"`, `"Seller"`, `"AttorneyInFact"`, `"LegalRepresentative"`, `"Employer"`, `"Employee"`); `step`: integer (min: 1); `embedded`: boolean }>; `name`: string or null; `message`: string or null; `editor_fields`: Array<object { `field_id`: string; `value`: string or number or boolean }>; `expires_at`: string or integer or null; `max_total_credits`: number or null } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`CostEstimate`](#costestimate) } |
| GET | `/v1/users/self` | `UserResource#me` | `X-Api-Key` | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`UserWithAccounts`](#userwithaccounts) } |
| GET | `/v1/accounts/{accountId}/webhooks/subscriptions` | `WebhookResource#get` | `X-Api-Key` or OAuth (`account:read`) | path `accountId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`WebhookSubscription`](#webhooksubscription) } |
| PUT | `/v1/accounts/{accountId}/webhooks/subscriptions` | `WebhookResource#register` | `X-Api-Key` or OAuth (`webhooks:write`) | path `accountId*`: string | required; `application/json` object { `events*`: Array<string>; `is_active*`: boolean; `url*`: string (format: uri) (max length: 255); `email*`: string (format: email) } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`WebhookSubscription`](#webhooksubscription) } |
| PUT | `/v1/accounts/{accountId}/webhooks/inactivate` | `WebhookResource#inactivate` | `X-Api-Key` or OAuth (`webhooks:write`) | path `accountId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`WebhookSubscription`](#webhooksubscription) } |
| GET | `/v1/webhooks/event-types` | `WebhookResource#list_event_types` | `X-Api-Key` or OAuth (`documents:read`) | None | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`WebhookEventType`](#webhookeventtype)> } |
| GET | `/v1/accounts/{accountId}/webhooks` | `WebhookResource#list_dispatches` | `X-Api-Key` or OAuth (`documents:read`) | path `accountId*`: string<br>query `endpoint_id`: string<br>query `event`: string<br>query `delivered`: string (`"true"`, `"false"`)<br>query `from`: integer<br>query `to`: integer<br>query `sort`: string<br>query `page`: integer<br>query `per-page`: integer (min: 1) (max: 50) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`WebhookDispatch`](#webhookdispatch)> } |
| POST | `/v1/accounts/{accountId}/webhooks/{historyId}/retry` | `WebhookResource#retry_dispatch` | `X-Api-Key` or OAuth (`webhooks:write`) | path `accountId*`: string<br>path `historyId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`WebhookDispatch`](#webhookdispatch) } |
| GET | `/v1/accounts/{accountId}/webhooks/endpoints` | `WebhookResource#list_endpoints` | `X-Api-Key` or OAuth (`account:read`) | path `accountId*`: string<br>query `url`: string (format: uri) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`WebhookEndpoint`](#webhookendpoint)> } |
| POST | `/v1/accounts/{accountId}/webhooks/endpoints` | `WebhookResource#create_endpoint` | `X-Api-Key` or OAuth (`webhooks:write`) | path `accountId*`: string | required; `application/json` object { `url*`: string (format: uri) (max length: 255); `email*`: string (format: email); `events*`: Array<string>; `name`: string (max length: 255); `is_active`: boolean; `signing_enabled`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`WebhookEndpoint`](#webhookendpoint) plus object { `secret`: string } } |
| DELETE | `/v1/accounts/{accountId}/webhooks/endpoints` | `WebhookResource#delete_endpoint_by_url` | `X-Api-Key` or OAuth (`webhooks:write`) | path `accountId*`: string<br>query `url*`: string (format: uri) | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| GET | `/v1/accounts/{accountId}/webhooks/endpoints/{endpointId}` | `WebhookResource#get_endpoint` | `X-Api-Key` or OAuth (`account:read`) | path `accountId*`: string<br>path `endpointId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`WebhookEndpoint`](#webhookendpoint) } |
| PUT | `/v1/accounts/{accountId}/webhooks/endpoints/{endpointId}` | `WebhookResource#update_endpoint` | `X-Api-Key` or OAuth (`webhooks:write`) | path `accountId*`: string<br>path `endpointId*`: string | required; `application/json` object { `url`: string (format: uri) (max length: 255); `email`: string (format: email); `events`: Array<string>; `name`: string (max length: 255); `is_active`: boolean; `signing_enabled`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`WebhookEndpoint`](#webhookendpoint) plus object { `secret`: string } } |
| DELETE | `/v1/accounts/{accountId}/webhooks/endpoints/{endpointId}` | `WebhookResource#delete_endpoint` | `X-Api-Key` or OAuth (`webhooks:write`) | path `accountId*`: string<br>path `endpointId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<any> (max items: 0) } |
| GET | `/v1/accounts/{accountId}/webhooks/endpoints/{endpointId}/secret` | `WebhookResource#endpoint_secret` | `X-Api-Key` | path `accountId*`: string<br>path `endpointId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`WebhookEndpointSecret`](#webhookendpointsecret) } |
| POST | `/v1/accounts/{accountId}/webhooks/endpoints/{endpointId}/secret/rotate` | `WebhookResource#rotate_endpoint_secret` | `X-Api-Key` or OAuth (`webhooks:write`) | path `accountId*`: string<br>path `endpointId*`: string | optional; `application/json` object { `keep_previous`: boolean } | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`WebhookEndpointSecret`](#webhookendpointsecret) plus object { `previous_secret_expires_at`: string (format: date-time) } } |
| POST | `/v1/accounts/{accountId}/webhooks/endpoints/{endpointId}/test` | `WebhookResource#test_endpoint` | `X-Api-Key` or OAuth (`webhooks:write`) | path `accountId*`: string<br>path `endpointId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: [`WebhookDispatch`](#webhookdispatch) } |
| GET | `/.well-known/oauth-protected-resource` | `OAuthResource#protected_resource_metadata` | Public | None | None | `200` `application/json` object { `resource`: string (format: uri); `authorization_servers`: Array<string (format: uri)>; `scopes_supported`: Array<string>; `bearer_methods_supported`: Array<string> } |
| GET | `/v1/documents/{documentId}/assignments/{assignmentId}/whatsapp-notifications` | `AssignmentResource#whatsapp_notifications` | `X-Api-Key` or OAuth (`documents:read`) | path `documentId*`: string<br>path `assignmentId*`: string | None | `200` `application/json` [`Envelope`](#envelope) plus object { `data`: Array<[`WhatsappNotification`](#whatsappnotification)> } |

## Error responses

OAuth endpoints are the exception to everything in this section: `/v1/oauth/token` and
`/v1/oauth/revoke` report failures as the flat RFC 6749 §5.2 object `{error, error_description}`,
and `/v1/oauth/userinfo` can report a framework error envelope. Both raise `Assinafy::OAuthError`, a subclass
of `Assinafy::ApiError` that exposes `#error` and `#error_description` separately rather than
flattening them into one message.


Assinafy can return errors as an application envelope:

```json
{
  "status": 404,
  "data": null,
  "message": "Resource not found."
}
```

Framework errors use this shape:

```json
{
  "name": "Not Found",
  "message": "Resource not found.",
  "code": 0,
  "status": 404
}
```

Typical statuses are `400` for invalid parameters or bodies, `401` for missing or invalid authentication, `404`
for an unavailable resource, `409` for a state conflict, and `500` for a server failure. All non-success responses
raise `Assinafy::ApiError`:

- `status_code` contains the HTTP or envelope status.
- `message` uses the API's `message`, `error`, or `name` value.
- `response_data` preserves the parsed response body.
- `error_name` exposes `name`; `error_code` exposes numeric framework codes or actionable codes such as
  `PlanRestricted`, `InsufficientScope`, `CreditCeilingExceeded`, `DocumentNotReady` and `ContractChanged`.
  `response_data['errors']` preserves field-level `{ field, code, message }` entries.
- `context` contains `status_code` and `response_data` for structured logging or support diagnostics, plus
  `www_authenticate` when the response carries that header.
- `rate_limit` returns `{ limit:, remaining:, reset: }` from the `X-Rate-Limit-Limit`, `X-Rate-Limit-Remaining`
  and `X-Rate-Limit-Reset` headers (reset in seconds), and `retry_after` returns the `Retry-After` seconds of a
  `429 Too Many Requests`; both are `nil` when the headers are absent. Wait at least `retry_after` seconds before
  retrying. Requests are limited per minute, per user when authenticated and per IP address otherwise.

Transport, timeout, and TLS failures raise `Assinafy::NetworkError`; caller-side validation failures raise
`Assinafy::ValidationError` before a request is sent.

## Operational notes

### Template operations

The deployed API and the SDK support these five template operations, which the OpenAPI document does not list.
Their request and response behavior is documented here so applications can use the complete template lifecycle.

| Method | Path | Ruby SDK method | Authentication | Request / response |
| --- | --- | --- | --- | --- |
| GET | `/v1/accounts/{account_id}/templates/{template_id}` | `TemplateResource#get` | Bearer token or `X-Api-Key` | No request body; returns an unwrapped `Template`-shaped object. |
| POST | `/v1/accounts/{account_id}/templates` | `TemplateResource#create` | Bearer token or `X-Api-Key` | Multipart PDF upload; returns an unwrapped `Template`-shaped object. |
| PUT | `/v1/accounts/{account_id}/templates/{template_id}` | `TemplateResource#update` | Bearer token or `X-Api-Key` | JSON partial update; returns an unwrapped `Template`-shaped object. |
| DELETE | `/v1/accounts/{account_id}/templates/{template_id}` | `TemplateResource#delete` | Bearer token or `X-Api-Key` | No request body; returns `nil` on success. |
| GET | `/v1/accounts/{account_id}/templates/{template_id}/pages/{page_id}/download` | `TemplateResource#download_page` | Bearer token or `X-Api-Key` | No request body; returns binary image bytes. |

### Assignment listing

`GET /v1/assignments` is scoped by the camelCase `accountId` query parameter. `AssignmentResource#list` supplies
it from the client default or the per-call override.

### Idempotent creation

`accounts.create`, `teams.create`, `signers.create`, `fields.create`, `tags.create` and `documents.upload` accept
`idempotency_key:`, sent as the `Idempotency-Key` header and never in the body. Repeating the request with the same
key returns the resource created first, as it is now, whatever the new body says. A key is case-sensitive and
belongs to the user (and OAuth app), workspace and route. A replay answers `404` when the resource was deleted and
`409` `IdempotencyKeyInUse` while the first request is still running. A refused request leaves its key free. With
OAuth, the key counts only when the token also has the resource's `read` scope.

```ruby
client.signers.create(full_name: 'Example Signer', email: 'signer@example.com', idempotency_key: 'signer-42')
# POST /accounts/{account_id}/signers   Idempotency-Key: signer-42
# { "full_name": "Example Signer", "email": "signer@example.com" }
client.documents.upload('contract.pdf', idempotency_key: 'upload-42')
```

### Assignment creation and retries

Pass `idempotency_key:` to `assignments.create`. The SDK sends `Idempotency-Key` only on that request.
A key belongs to a document for assignments, a workspace for envelopes and a template for generated documents.
Each key is case-sensitive and has no time limit. Reusing it returns the first creation even if the body changes.
Assignments return the current assignment. A template returns the document as it is now with `assignment: nil`, so
read the document for its assignment. OAuth assignment replay needs `documents:read` alongside `documents:write`.

A [SendConflict](#sendconflict) extends the error envelope on `409`. For `IdempotencyKeyInUse`, wait for the
original request to finish before trying the same key. For `CreditCeilingExceeded`, read `total_credits` and
`max_total_credits` from `error.response_data` and obtain approval for any increase. A conflict without a code
can indicate a visibility or team change. Check the resource and permissions before proceeding.

### Assignment fields

Virtual assignments require a nonempty signer list. Collect uses the signer IDs of the placed fields.
List each contact once, except for [two signing capacities](GUIDE.md#two-signing-capacities).
Every listed collect signer needs a field. Steps, scheduled sends and envelope documents require every signer
to be listed. Assignment estimates retain IDs, methods, capacities, steps and embedding settings. Each inferred
collect signer adds one pricing entry. Template estimates send `role_id`, `verification_method`,
`notification_methods`, `sign_as`, `step` and `embedded` when present. Assignment and template estimates include
`hide_signers` and `hide_signer_count`; a template estimate can also include `require_signature_image`.

A collect field accepts `field_name` (text of up to 255 characters) and `field_required` (Boolean). They replace the
definition's name and `is_required` on this document only; omit them or send `nil` to use the definition. They do not
apply to `signature`, `initial` or `signatureDate` fields.

Set `require_scroll_to_end: true` on an immediate or scheduled assignment to request a scroll declaration.
Read it on the open signing page with `assignments.signer_document(signer_access_code: code, expand: 'require_scroll_to_end')`.
Pass `scrolled_to_end: true` to `assignments.sign` or `signer_documents.sign_multiple` only after the signer reaches
the end of each document. The SDK sends this flag in the query. A missing declaration where required returns
`400 ScrollToEndRequired`. The certificate records the declaration.

A deadline must be at least one hour ahead and no later than `2106-02-07T06:28:15Z`. ISO 8601 timestamps
without an offset use UTC. A date alone means 23:59 UTC. Assignment creation, template generation and resets
also accept Unix seconds as integers or numeric strings. Zero, empty text and null mean no deadline.
Pass an explicit `nil` to clear a deadline on reset.

`message` must be a string. `copy_receiver_ids` must be an array of non-empty signer IDs. `reminder`
accepts `daily` or `weekly`. The Ruby `copy_receivers:` option is translated to `copy_receiver_ids` on the wire.
`AssignmentResource.build_payload` rejects other shapes locally, so `Client#upload_and_request_signatures`
fails before it uploads a document or creates signers.

### Hidden signers

On paid plans, `hide_signers: true` keeps the signers of an assignment, envelope or template document from seeing
each other. Add `hide_signer_count: true` to withhold how many there are; it requires `hide_signers: true`. Neither is
available with a `DigitalCertificate` signer. The SDK checks both rules before sending, except the certificate rule on
templates, which the API checks. Other plans answer `403 PlanRestricted`. Signers still see who sent the document, and a
signer who watches it is told who declined. The workspace, approvers and copy receivers still see the whole document. With a
hidden count, `documents.verify` returns `signer_count` and `completed_count` as `nil` for everyone. The options are
set on creation only, and documents added later to an envelope inherit them.

### Approval, handoff and replacement

Include `approvers` and `allow_handoff` in both assignment estimation and creation. Scheduled sends
reuse the creation payload. Envelopes accept `allow_handoff` at the top level. An approver has an
`id` and optional `verification_method` (`Email` or `Whatsapp`). Every approver must approve before step
one. An approver rejects with `assignments.decline`. See [the full flow](GUIDE.md#approvals-and-recipient-changes).

The three participant calls require a verified `signer-access-code` in the query. Before email verification
they can return `400 EmailVerificationRequired`. A closed code returns `410`. The approval body carries
`scrolled_to_end` when explicitly supplied. For handoff, provide a name and the email or WhatsApp number
required by the original invitation. A null `handoff` in the workflow means transfer is unavailable.

The two workspace calls use the current signer's ID in the path. For a replacement,
`replacement_signer_id:` becomes `signer_id` in the request body. Both transfers require the ordered
`document_ids` and a reason of up to 255 characters. A `409` can indicate a changed list or recipient.
Fetch the current state before requesting confirmation again. A `403 PlanRestricted` means the plan
does not include the operation. `signers.workflow` returns `role` and `handoff`, and both `handoff` and
`assignments.replacement_preview` carry a [`SignerReplacementPreview`](#signerreplacementpreview). `approve`,
`handoff` and `replace_signer` return an empty array.

### Base URL

`base_url` must be an absolute `http`/`https` URL with a host. Other schemes, scheme-less hosts, and relative
paths raise `Assinafy::ValidationError` at construction rather than sending credentials to them.
`Configuration#base_url=` and `#timeout=` apply the same validation. The `User-Agent` header is set on every
request.

### Account identity, team access and language

See [account identity](GUIDE.md#account-identity) for initial and partial identity writes and
[teams and visibility](GUIDE.md#teams-and-visibility) for complete calls. Accounts without a saved
identity return null values even for address properties. Account identity and credential reach require
an owner and are unavailable to third-party OAuth clients. Credential flags control the visibility of
existing API keys and OAuth grants. Team reads use `teams:read`. Owners manage teams with `teams:write`.

A document uploaded without a team is workspace-visible. Move a template with `templates.set_team(id, team_id)`
and the `templates:write` scope. New documents inherit that team. An explicit different team returns `400`.
Existing documents keep their team. Use `envelopes.set_team` to move a document in an envelope with the rest of it.
For moves, pass an explicit `nil` for JSON
`{"team_id":null}`. To delete a team and release its contents to the workspace, pass `move_to: ''` for
`?team_id=`. Omitting the destination refuses deletion of a nonempty team.

Owners can update `require_mfa` with a boolean through `accounts.update`. This policy applies to member logins
in Assinafy applications. API keys and third-party OAuth grants keep working. Enabling the policy requires
MFA on the owner's own account (`409 OwnerMfaRequired`). `users.me` returns [UserWithAccounts](#userwithaccounts).
OAuth applications use `oauth.userinfo` with `openid`.

`signers.set_language` sends the signer access code only in the query and a JSON language in the body.
The API accepts regional variants before verification and saves `pt-BR` or `en` for future requests.

### Document upload and tags

`DocumentResource#upload` sends multipart `file` and optional `team_id`. The API names the document after the uploaded
file name. Rename it with `DocumentResource#rename`. Uploads accept PDF, DOC, DOCX and ODT; Word and OpenDocument
files are converted to PDF. Documents and templates are limited to 25 MB, checked locally together with the
extension and, for PDFs, the `%PDF-` header. Templates accept PDF only.

`DocumentResource#cancel` stops a `pending_signature` or `pending_identity_review` document and keeps it as
`rejected_by_user`; `#delete` runs the same cancellation before deleting. Both answer `409` `EnvelopeOpen` for a
document of an open envelope, and `cancel` answers `409` `DocumentClosed` once every signer has signed.

`documents.delete(id, unassigned_only: true)` checks for an assignment and deletes in one operation.
Any existing assignment causes `409 DocumentAssigned` without cancellation. A scheduled send still waiting
to run does not count as an assignment. Deleting its document makes that future send fail.

`DocumentResource#list` accepts `tags` as a comma-separated String or an Array of tag IDs, which the SDK joins
with commas. Matching documents carry every listed tag. Use names for `DocumentResource#replace_tags`
and `#append_tags`. Unknown names can create new tags, including when a string looks like an ID.
Use the returned tag ID with `DocumentResource#detach_tag`. Tag names are limited to 64 characters
after whitespace normalization and are compared ignoring case and accents. `DocumentResource#list_tags` accepts
`expand:` with `in_use`, `documents_count`, `templates_count` and `default_for_templates_count`.

### Document retention

The [retention workflow](GUIDE.md#document-retention) requires an owner's API key. The hidden list
accepts up to 100 rows per page and defaults to 20. Use `erases_on` to restore a document in time.
Disabling the period leaves already hidden documents scheduled for erasure. Loss of plan eligibility
pauses erasure until eligibility returns. Restoration and certified-copy operations can return 410
after erasure. Hash verification retains the record and reports `erased_at`.

### Contract tracking

Contract terms belong to an existing document; setting terms never uploads, sends, or signs the document.
`ContractResource#update` creates or partially changes the terms. Explicit `nil` values remain JSON null so they
clear nullable fields. To record a signed amendment, renewal, or termination instrument, upload that document and
set its `parent_document_id`, `relation_type`, and changed terms; the delta applies after the instrument is
certificated. `#get` reads the terms or an instrument, and `#related` always reads the root family.

The hourly lifecycle moves active contracts through notice, expiry, and automatic renewal. `#renew` starts the
next term immediately; sending the current `term` makes a lost-response retry safe. `#terminate` closes the
contract and records its optional reason. Writers can send the `updated_at` they read as an optimistic-lock
precondition; the API refuses a stale write with `409`. Reads remain available without the contract-tracking
plan, while writes answer `403` when the plan lacks the feature. OAuth reads require `documents:read`, and writes
require `documents:write`.

### KPI statistics

`UserResource#stats` and `AccountResource#stats` validate `granularity` (`monthly` or `daily`) and `month`
(`YYYY-MM`) locally before sending. Daily statistics require `month`.

### OAuth response shapes

`/v1/oauth/token` and `/v1/oauth/userinfo` return flat JSON. Discovery endpoints return bare metadata.
The SDK passes those objects through. A successful revocation returns an envelope with `data: []`,
which `OAuthResource#revoke` discards and returns `nil`. OAuth errors carry `error` and `error_description`.

`/v1/oauth/token` and `/v1/oauth/revoke` are unauthenticated routes that identify the client
through `client_id` in the body, so the SDK strips `X-Api-Key`/`Authorization` from them.
`OAuthResource#authorization_server_metadata` reaches a different host
(`auth.assinafy.com.br`) and is stripped for the same reason. A URL override must be an absolute HTTPS URL
without userinfo or fragment; anything else raises `Assinafy::ValidationError`.

`/.well-known/oauth-protected-resource` is served from the host root, outside the `/v1` prefix
that `base_url` carries.


### Token refresh

The SDK does not refresh access tokens automatically. Persist `expires_in` alongside the token and
call `OAuthResource#refresh` before expiry. A refresh token is issued only when `offline_access` was
both requested and consented.

Every refresh returns a new refresh token, valid for another 30 days, and retires the one sent, so a
connection only expires after 30 days without a refresh. Reusing a retired refresh token ends the
whole connection. Store the new refresh and access tokens before using either, rebuild the client with
the new access token, and run one refresh at a time per connection. `OAuthResource#refresh`, and
`#token` with the `refresh_token` grant, raise `Assinafy::Error` rather than return a success whose
`refresh_token` is missing, blank, or the one sent; handle that like `invalid_grant`.

The SDK never retries token requests; do not add middleware that does. After an ambiguous failure — a
timeout, a reset connection, a `5xx` — the server may have rotated the token without the response
arriving. Re-read the stored refresh token: if it is still the one you sent, never send it again; ask
the user to connect again. Proceed only if another worker has since stored a different one. Only a
failure that provably happened before the request was sent (DNS resolution, a refused connection, a
failed TLS handshake) is safe to retry. On an API `401`, refresh once; if that fails, or on
`invalid_grant`, ask the user to connect again.

When a user disconnects, revoke the refresh token in storage at that moment with `OAuthResource#revoke`,
then delete the stored tokens. Revoking a rotated token also answers `200`, so revoking a stale copy can
look successful while the connection stays active.

### Verification and notification methods

Verification and notification methods are coupled per signer: the omitted side is inferred from the other, and
when both are omitted both are `Email`. Exactly one notification method is allowed. Allowed pairs: `Email` with
`Email`, `Whatsapp` with `Whatsapp`, and `DigitalCertificate` or `IdDocumentFaceMatchBasic` with either. `Email`
costs 0 credits; `Whatsapp` costs its WhatsApp notification (0.4 credits on Pro, 0.45 on other paid plans);
`DigitalCertificate` adds the plan's certificate price per signer (`SignatureDigitalCertificate`, on every envelope
document the signer signs); `IdDocumentFaceMatchBasic` adds Free 1.5, Standard 1, Pro 0.5 or 0.25 credits on other
plans (`VerificationIdDocumentFaceMatchBasic`, once per envelope signer). `estimate_cost` returns the exact charge.
On the free plan, creation answers `429` `FreePlanEmailLimit` with `Retry-After` once the daily signer email
limit is reached. `429` `FreePlanEmailLimitExceeded` means the invitations exceed a whole day's limit: send to fewer
signers instead of retrying.

### Digital-certificate signing

`DigitalCertificate` has the signer sign with their own ICP-Brasil certificate (A1 or A3) through the Web PKI
browser extension, producing a qualified PAdES signature. It requires the Digital Certificate account feature, a
CPF or CNPJ in the signer's `government_id` (accepted by both `SignerResource#create` and `#update`), a
`method: 'virtual'` assignment, and that the signer is alone in its signing step. `AssignmentResource#create` and
`#estimate_cost` reject any other assignment method with `ValidationError`; its stable
`errors[:code]` is `digital_certificate_requires_virtual`. A CPF requires that person's certificate (an e-CPF, or
an e-CNPJ naming them as legal representative); a CNPJ requires an e-CNPJ for that company, from any of its
representatives.

A template with positioned signer fields creates a collect assignment, so it cannot be used with a
`DigitalCertificate` signer. Use a template without positioned signer fields for certificate signing.

Certificate signers complete the signature in Assinafy's hosted signing flow, reached through the assignment's
`signing_urls`. The SDK does not wrap the two-step Web PKI handshake (`/signers/certificate/start`,
`/signers/certificate/complete`), whose authentication and request/response schemas are not part of the OpenAPI
contract. Once the flow completes, the `pades` artifact returns the qualified signature.

### Biometric identity verification

`IdDocumentFaceMatchBasic` requires its account feature and a valid CPF in the signer's `government_id`.
It uses government ID photos, a photo holding the ID and liveness, and adds a per-signer fee to the chosen
Email or Whatsapp notification. Call `estimate_cost` or `estimate_cost_from_template` for the current total.
Both assignment methods and template generation accept this verification method.

With the signer access code, read `signers.identity_verification`; after the signer explicitly consents to
biometric processing, call `signers.start_identity_verification(consent: true, signer_access_code: code)`.
Open the returned capture URL unchanged, including its fragment; it is a bearer link, so keep it out of logs
and browser storage. The status response backfills pending provider decisions. `can_start` is true only before
any session or after Expired; Pending, InReview, Approved, Declined and Abandoned cannot restart. A restart
replaces an Expired session without another charge. Declined or Abandoned requires a new document and assignment.

During InReview the signer may view, confirm data and sign. Certification waits for account approval; once all
signers sign, the document can be `pending_identity_review`. Read `assignments.identity_review`, download only
names from its `images` with `identity_review_image`, and submit `decide_identity_review(decision: 'Approved')`
or `decision: 'Rejected'` while the document is pending_signature or pending_identity_review. Rejection cancels
the document and notifies signers and copy receivers. Optional `note:` (at most 2000 characters) is recorded in
activities and sent to the provider; it is never shown to the signer. Images are fetched from the provider,
available only during InReview, and must not be cached. Evidence images and decisions require an API key; third-party OAuth applications
can read the review summary with `documents:read`, but cannot fetch images or decide it. The review retains summaries, with `evidence_available`
false when none is retained or fetched. Direct approvals expose evidence through the signer_identity_verified
activity instead. Observe signer_identity_review_required, signer_identity_review_approved,
signer_identity_review_rejected, signer_identity_verified and signer_identity_verification_failed events.

### Webhook endpoints and deliveries

An account can have 1 webhook endpoint, or up to 3 on paid plans; each has a distinct URL, its own events, and its
own signing setting, and every active endpoint subscribed to an event receives it. Creation with
`signing_enabled: true` returns a `secret` once: store it immediately. OAuth apps cannot read it later, but can rotate it with `webhooks:write`;
store the newly returned secret. `keep_previous: true` retains the old secret for 24 hours of dual signing. `#list_endpoints(url: registered_url)` finds an exact URL match and
`#delete_endpoint_by_url(registered_url)` deletes that endpoint, returning `nil`. `WebhookResource#create_endpoint`
and `#update_endpoint` accept only `url`, `email`, `events`, `name`, `is_active`, and `signing_enabled`.
`#register`, `#get`, and `#inactivate` (`/webhooks/subscriptions`, `/webhooks/inactivate`) act on the account's
oldest endpoint; `#register` accepts only `url`, `email`, `events`, and `is_active`. New or changed endpoint URLs
must be absolute HTTPS URLs; the SDK rejects other schemes locally, while the API also refuses private, loopback,
link-local, and other reserved destination addresses.

Each delivery is a JSON `POST` carrying `webhook-id` (stable across attempts of one event to one endpoint; use it to
deduplicate), `webhook-timestamp` (Unix seconds), and, when signing is enabled, `webhook-signature`. Any `2xx` is
success. An event gets up to 6 attempts, about 10 minutes apart, for network failures, timeouts, `408`, `429` or `5xx`;
other failures are final. After 10 failed deliveries the endpoint pauses. Probes run after 3 minutes, then 15,
then 60, then every 6 hours; while the endpoint is active, success resumes delivery of missed events oldest first. `WebhookResource#retry_dispatch` forces a
redelivery, and `#list_dispatches` filters by `endpoint_id`. The body is a [`WebhookEvent`](#webhookevent).

Signatures follow the [Standard Webhooks](https://www.standardwebhooks.com) specification: `webhook-signature`
holds space-separated `v1,<base64 HMAC-SHA256>` entries over `{webhook-id}.{webhook-timestamp}.{raw body}`, keyed
with the base64-decoded part of the secret after `whsec_`. `WebhookVerifier#verify_delivery(raw_body, headers,
tolerance: 300, now: Time.now.to_i)` checks them in constant time and rejects timestamps more than `tolerance`
seconds from `now`. It accepts Rails `request.headers`, a Rack env (`HTTP_WEBHOOK_ID`), or a plain Hash, and
returns `false` rather than raising. `WebhookVerifier#verify(raw_body, hex_signature)` remains for receivers whose
own gateway signs bodies with a hex HMAC-SHA256.

### Webhook event payloads

Every delivery uses the [WebhookEvent](#webhookevent) envelope. The table shows the actor, affected
entity and top-level `payload` keys from the published examples. Keys can vary by actor or channel.
Events without parameters may carry `[]` or `null`. Verify the raw body and store the delivery ID with
the work to process before returning a 2xx response. For delivery failures, use
`documents.notification_history` to read the error code.

| Event | Subject | Object | Payload fields |
| --- | --- | --- | --- |
| `document_uploaded` | User | Document | None |
| `document_metadata_ready` | User | Document | None |
| `document_prepared` | User | Document | None |
| `assignment_created` | User | Document | `user_name`, `user_email`, `user_telephone` |
| `signature_requested` | User | Document | `signer_full_name`, `signer_email`, `signer_whatsapp_phone_number`, `notification_method` |
| `signature_reminder_sent` | Document | Document | `signer_full_name`, `signer_email`, `signer_whatsapp_phone_number`, `notification_method` |
| `signature_request_delivery_failed` | Signer | Document | `signer_full_name`, `signer_email`, `signer_whatsapp_phone_number`, `notification_method` |
| `signature_request_delivered` | Signer | Document | `signer_full_name`, `signer_email`, `signer_whatsapp_phone_number`, `notification_method` |
| `signature_request_opened` | Signer | Document | `signer_full_name`, `signer_email`, `signer_whatsapp_phone_number`, `notification_method` |
| `signer_created` | User | Signer | `signer_full_name` |
| `signer_email_verified` | Signer | Document | `signer_full_name`, `signer_email` |
| `signer_whatsapp_verified` | Signer | Document | `signer_full_name`, `signer_whatsapp_phone_number` |
| `signer_data_confirmed` | Signer | Document | `signer_full_name`, `signer_email`, `signer_whatsapp_phone_number`, `verification_method` |
| `signer_viewed_document` | Signer | Document | `signer_full_name` |
| `signer_identity_verified` | Signer | Document | `signer_full_name`, `evidence` |
| `signer_identity_verification_failed` | Signer | Document | `signer_full_name`, `reason` |
| `signer_identity_review_required` | Signer | Document | `signer_full_name`, `reason_codes` |
| `signer_identity_review_approved` | Signer | Document | `signer_full_name`, `reviewer_id`, `reviewer_name`, `reason_codes` |
| `signer_identity_review_rejected` | Signer | Document | `signer_full_name`, `reviewer_id`, `reviewer_name`, `note` |
| `document_approved` | Signer | Document | `signer_full_name` |
| `approval_rejected` | Signer | Document | `signer_full_name`, `reason` |
| `signer_handoff` | Signer | Document | `signer_full_name`, `replacement_name`, `sender_name`, `sign_as`, `reason` |
| `signer_replaced` | User | Document | `signer_full_name`, `replacement_name`, `sender_name`, `sign_as`, `reason` |
| `signer_signed_document` | Signer | Document | `signer_full_name` |
| `signer_rejected_document` | Signer | Document | `signer_full_name` |
| `user_rejected_document` | User | Document | `user_name` |
| `document_expiring` | Document | Document | None |
| `document_expired` | Document | Document | None |
| `document_ready` | Account | Document | None |
| `document_processing_failed` | Account | Document | `error_message` |
| `template_created` | User | Template | None |
| `template_processed` | User | Template | None |
| `template_processing_failed` | Account | Template | `error_message` |
| `document_contract_updated` | Account or User | Document | `user_name`, `end_date`, `changes`, `changed` |
| `document_contract_renewal_notice` | Account | Document | `end_date` |
| `document_contract_expiring` | Account | Document | `days_before`, `end_date` |
| `document_contract_expired` | Account | Document | `end_date`, `changes`, `changed` |
| `document_contract_renewed` | Account or User | Document | `user_name`, `end_date`, `changes`, `changed` |
| `document_contract_terminated` | User | Document | `user_name`, `reason`, `end_date`, `changes`, `changed` |
| `document_contract_amended` | Account or User | Document | `document_id`, `relation_type`, `number`, `changes`, `end_date`, `changed`, `user_name` |
| `document_contract_amendment_updated` | User | Document | `user_name`, `parent_document_id`, `relation_type`, `terms`, `changed` |

### Envelopes, embedding and downloads

`client.envelopes` groups up to 20 existing processed documents and 20 signers. Create with `name`,
`signers: [{ id: ... }]` and `documents: [{ id: ..., signer_ids: [...] }]`; each document retains its own
assignment and status. All documents must belong to the same team, or to none. Each envelope allows 2,000 fields and 100 copy recipients in total. Each virtual signer
counts as one field per document. The service checks existing totals when adding a document.
Every listed signer must be on a document. Certificate signers are alone on each of their
virtual documents; collect documents require positioned fields for exactly their `signer_ids`.
`estimate_cost` checks the same body without sending or charging. `create(..., idempotency_key:)` deduplicates
lost-response retries within the workspace. Keep the key for that logical creation; deleting the envelope also
removes its idempotency result. `max_total_credits` belongs on the envelope creation body, or on `add_document`;
it is not a per-document creation field. `update(message: nil)` clears the message; `document_ids` reorders all
its documents. Cancel notifies recipients, remove-document cancels that open document, and delete requires the
envelope to be closed and preserves its documents. Downloads return ZIP bytes.

Embedded signing requires the Embed feature and API-key authentication; third-party OAuth cannot
manage origins or create sessions. Register exact origins through `accounts.create_embed_origin`, mark an
Email/Whatsapp signer `embedded: true`, then call `assignments.create_embed_session`. Load its returned URL in
an iframe within five minutes. `exchange_embed_session` is normally called by Assinafy's embed page; its token
is consumed even on a `409`. It sends no workspace credentials and is never retried by the SDK.

`signer_documents.download` requires `signer_access_code:` and defaults to `original`; the published route serves
only the original while the code is active. Use `send_certified_copy` to send a fresh link to the signing contact,
`download_certified_copy` for PDF bytes (optional `pades: true`), and `resend_certified_copy` for an expired link.
Both calls check that the download token is 64 lowercase hexadecimal characters. Missing PAdES files raise `ApiError` with status 404.
No workspace credentials are sent. Download links last seven days initially and 30 minutes when resent;
expired-link `302` responses raise `ApiError` and are not followed. The signing code closes 30 minutes after the
signer finishes all their documents. Signing summary/branding and certified-copy delivery remain available;
other signer calls can answer `410`.

### Templates and spending limits

`documents.create_from_template` accepts a role's existing signer `id`, or `email` with `name` to reuse/create the
signer; add `whatsapp_phone_number` for a signer on WhatsApp. A signer may also be the copy receiver. Several contacts can sign in one role, with an entry each. A copy
receiver's method and step are ignored upstream. Each editor field needs text, a number or `true` as its `value`. Creation returns an uploaded document with `assignment: nil`; follow document
status or webhooks until `pending_signature` or `failed`. `wait_until_ready` waits for document metadata and may
return before a template's assignment exists. Pass `idempotency_key` in the payload or options Hash (options take precedence) to avoid
creating duplicate documents. Assignment, template and envelope creation accept `max_total_credits`; a price
above it answers `409` with `CreditCeilingExceeded`. Template processing may fail later if the cost increases,
without charging. `accounts.usage` reports balances and `accounts.get(expand: 'signing_features')` reports the
available signing features. Usage is not available to third-party OAuth apps.

### Notifications and document reads

`SignerEmailFailed` controls failed invitation email alerts in `users.update_notification_preferences` and
`accounts.update_notification_policy(events: ...)`. It is unavailable in push preferences. Inspect
`documents.notification_history` for each recipient's delivery status and failure code.

`users.push_preferences` and `update_push_preferences` manage eight personal phone-push flags, independently of
email preferences. `accounts.notification_policy` reads workspace event rules; owners change partial rules with
`update_notification_policy`. OAuth applications cannot access these personal/workspace notification settings.
`webhooks.test_endpoint` sends an actual test delivery, even to a paused or inactive endpoint.

`documents.list`, `documents.search` and the signer document lists and searches accept `method` (`virtual`
or `collect`), `status`, `tags`, `search`, `envelope_id`, `sort`, `page` and `per_page`. Arrays of statuses or tag
IDs become comma-separated strings. Match any listed status and all listed tags. Signer codes ignore tags.
Use `list_as_workspace` or `search_as_workspace` for workspace filters without a signer code.

`documents.details/get(..., expand:)` accepts `envelope_id` and `envelope`; list/search accept `envelope_id`.
`thumbnail` and `download_page` accept `artifact: 'certificated'` for signed renders, which must not be cached.
Search with `expand: 'awaiting_certification'` to distinguish a fully signed document still marked
`pending_signature` from one awaiting signatures. With a signer code, `signer_documents.list` includes
`is_readable`. A false value means to open that document's own link to satisfy its identity check.
Document activities accept sort/page/per_page; `activities` preserves the Array return, and `activities_page`
returns pagination metadata. Envelope activities are always paginated.

### Scheduled sends, capacities and watchers

`assignments.schedule(document_id, payload, send_at:)` and
`envelopes.schedule(payload, send_at:)`. Both reuse the corresponding creation payload validators and return
`ScheduledSend` without sending or charging now. `send_at` is ISO 8601 (no offset means UTC) or Unix seconds,
from one hour to 90 days ahead; every explicit document deadline must be at least two hours after it.
Scheduling requires an active paid plan or contract. A document can have only one pending/processing send. The worker runs about every five minutes and applies
the original member's permissions, balance, plan and credit ceiling at delivery time. Failure leaves a `failed`
record and emails that member, or active owners if the member left. Scheduling does not reserve balances or
prevent immediate assignment creation, and does not support an idempotency key.

`scheduled_sends.list(document_id:, page:, per_page:)` returns all states, newest first; all scheduled-send
operations require `documents:write`, including listing. `cancel(id)` cancels only pending sends;
`send_now(id)` creates the assignment/envelope immediately. A refused send-now remains pending, so cancel it
if a later attempt is unwanted. On the free plan a send can stay `pending` with `next_attempt_at` for up to
seven days while the daily signer email limit is full, and `send_now` answers `429` `FreePlanEmailLimit`. Repeating send/cancel after a terminal state raises `ApiError` with 409.

Assignments, template signing roles and envelope signers accept `sign_as`, which defaults to `Sign`.
See `AssignmentResource::SIGNER_CAPACITIES` for the allowed values. The sender's stated capacity prints on
the certificate and is fixed at creation. Read it with `documents.signer_capacities(id)`. An envelope uses the
same capacity on every document for that signer, including later additions. Template copy receivers ignore it.

`documents.set_watchers(id, watcher_ids)` replaces up to ten workspace contacts with email addresses;
`[]` clears them. `documents.watchers(id)` reads them in order. Watchers receive a completion, decline or
expiry email with the document name and sender, without a link/file, independent of workspace notification
policy. Change them only while the document is open. A signer who is also a watcher receives both emails.

`documents.notification_history(id)` adds nullable delivery/open timestamps to each signer's records.
Opens can come from link scanners or mail clients and are not proof of human reading. Manual envelope reminders
have `envelopes.estimate_resend_cost(id, signer_id)`; one reminder covers the whole envelope and returns
`ResendCostEstimate` (`total`, not `total_credits`). An estimate does not check timing eligibility. Manual reminders
refuse expired requests, repeats within two minutes, or more than ten reminders in 24 hours; envelope and document
reminders share that limit.

Creation accepts `reminder: 'daily'` or `'weekly'` for automatic email reminders on weekdays from 09:00 to 18:00
São Paulo time, at most five per signer. Envelope reminders cover all remaining documents and later additions.
They are unavailable on the Free plan and stop on completion, closure, deadline, permanent bounce, spam report,
or `signers.stop_reminders(signer_access_code:)`. Stopping is idempotent and leaves manual reminders and the
deadline notice enabled.

### Signing and explicit empty values

Set `require_signature_image: true` when creating or scheduling an assignment or envelope, when generating a
document from a template or when calling `upload_and_request_signatures`. A virtual signer must have a stored
signature image. A previous image counts. The setting applies to later envelope additions. A missing image
returns `400 SignatureMissing` for both individual and batch signing. Certificate signers need no image.
The SDK preserves `false` and treats `nil` as omitted. Assignment estimates omit the flag.

Use `assignments.sign(document_id, assignment_id, [], signer_access_code:)` for virtual assignments after
terms, contact confirmation and OTP verification. For collect assignments, store both `signature` and
`initial` images (PNG or JPEG) first, even if no initial field is placed. Supply the required item values. Use booleans for checkboxes, exact option text for choices, and text or numbers
for numeric fields. A required checkbox must be true. Optional values can be absent or null. Omitted
read-only dates are filled by the server, optional fields may remain empty, and an omitted required field
fails. Image fields use stored images and `signatureDate` uses the server's signing timestamp. The SDK passes
empty String values through; the API still rejects them for required fields, including signature fields.
The API returns the signer's assignment, without signing URLs, with only their items and other parties' contact
details and government IDs null. A completed request may be repeated safely, but the SDK never retries it
automatically.

`signers.update` preserves explicit nil or empty String for email, WhatsApp number and government ID, so
callers can clear them. Omitted fields remain unchanged; full_name cannot be cleared. Verified contact
channels on unfinished requests cannot be changed, and changes to unverified channels invalidate old links.
Links that open a document without a typed code (certificate and biometric verification) keep working unless the
update sends `cancel_previous_links: true` with the new email or number. It cannot accompany a cleared contact and
sends nothing: call `assignments.resend_notification` to deliver the new link. A signer who has already signed keeps
their link.
`signers.confirm_data` only changes email, WhatsApp number and accepted terms; use workspace signer updates
for name and government ID. Field validation sends an explicit nil as JSON null and leaves required/optional
validation to the API; zero remains a value. A missing batch `value` key is rejected locally.

## SDK-only helpers and aliases

These public functions do not map one-to-one to an API operation. Their source comments provide parameter,
return-value, and usage details.

| Public function | Purpose | Source documentation |
| --- | --- | --- |
| `Assinafy::Client.new` | Construct a client with keyword configuration. | [`client.rb`](../lib/assinafy/client.rb) |
| `Assinafy::Client.create` | Construct a client from positional API-key and account arguments. | [`client.rb`](../lib/assinafy/client.rb) |
| `Assinafy::Client.from_config`, `.from_hash` | Construct a client from string- or symbol-keyed configuration. | [`client.rb`](../lib/assinafy/client.rb) |
| `Client#faraday_connection` | Return the configured Faraday connection for advanced integration. | [`client.rb`](../lib/assinafy/client.rb) |
| `Client#upload_and_request_signatures` | Upload, optionally wait, create signers, and create a virtual assignment. | [`client.rb`](../lib/assinafy/client.rb) |
| `Client#oauth`, `#accounts`, `#teams`, `#users`, `#documents`, `#contracts`, `#signers`, `#signer_documents`, `#assignments`, `#envelopes`, `#scheduled_sends`, `#webhooks`, `#templates`, `#fields`, `#tags`, `#webhook_verifier` | Return the client's resource and helper instances. | [`client.rb`](../lib/assinafy/client.rb) |
| `Assinafy::Configuration.new`, `.from_hash` | Build configuration directly or from string/symbol keys. | [`configuration.rb`](../lib/assinafy/configuration.rb) |
| `Configuration#auth_headers` | Return the selected API-key, bearer, or empty authentication header set. | [`configuration.rb`](../lib/assinafy/configuration.rb) |
| Configuration readers/writers: `api_key`, `token`, `account_id`, `base_url`, `webhook_secret`, `timeout`, `logger` | Read or update configuration values; `base_url=` and `timeout=` validate like the constructor. Construct a new client to apply changes. | [`configuration.rb`](../lib/assinafy/configuration.rb) |
| `DocumentResource#activities_page` | Read activities with pagination metadata; `#activities` retains its Array return. | [`document_resource.rb`](../lib/assinafy/resources/document_resource.rb) |
| `DocumentResource#get` | Alias for `#details`. | [`document_resource.rb`](../lib/assinafy/resources/document_resource.rb) |
| `DocumentResource#wait_until_ready` | Poll document details until processing succeeds, fails, or times out. | [`document_resource.rb`](../lib/assinafy/resources/document_resource.rb) |
| `DocumentResource#fully_signed?`, `#signing_progress` | Derive completion state from document assignment data. | [`document_resource.rb`](../lib/assinafy/resources/document_resource.rb) |
| `SignerResource#validate_create!` | Validate and normalize a signer-create body without a network request. | [`signer_resource.rb`](../lib/assinafy/resources/signer_resource.rb) |
| `SignerResource#find_by_email` | Page through a successful search and return a case-insensitive match or `nil`. | [`signer_resource.rb`](../lib/assinafy/resources/signer_resource.rb) |
| `SignerDocumentResource#document` | Alias for `#current`. | [`signer_document_resource.rb`](../lib/assinafy/resources/signer_document_resource.rb) |
| `SignerDocumentResource#list_as_workspace`, `#search_as_workspace` | List/search a signer's documents with workspace credentials; `#list`/`#search` require the signer access code and send only it. | [`signer_document_resource.rb`](../lib/assinafy/resources/signer_document_resource.rb) |
| `WebhookResource#update` | Alias for `#register` (acts on the oldest endpoint). | [`webhook_resource.rb`](../lib/assinafy/resources/webhook_resource.rb) |
| `AssignmentResource.build_payload` | Validate and normalize virtual or collect assignment bodies locally. | [`assignment_resource.rb`](../lib/assinafy/resources/assignment_resource.rb) |
| `WebhookVerifier.new`, `#verify_delivery` | Verify a Standard Webhooks delivery (`webhook-id`, `webhook-timestamp`, `webhook-signature`) with the endpoint's `whsec_` secret, rejecting timestamps outside the tolerance (default 300 seconds). | [`webhook_verifier.rb`](../lib/assinafy/support/webhook_verifier.rb) |
| `WebhookVerifier#verify` | Verify a hex HMAC-SHA256 signature added by the receiver's own gateway. | [`webhook_verifier.rb`](../lib/assinafy/support/webhook_verifier.rb) |
| `WebhookVerifier::SECRET_PREFIX`, `::DEFAULT_TOLERANCE` | The `whsec_` secret prefix and the default 300-second timestamp tolerance. | [`webhook_verifier.rb`](../lib/assinafy/support/webhook_verifier.rb) |
| `WebhookVerifier#extract_event`, `#event_type`, `#event_payload`, `#event_object`, `#event_subject`, `#event_data` | Parse and access webhook envelope fields; `event_data` is retained as a compatibility helper. | [`webhook_verifier.rb`](../lib/assinafy/support/webhook_verifier.rb) |
| `Assinafy::Error.new`, `#context` | Construct/read the SDK base error and its structured context. | [`errors.rb`](../lib/assinafy/errors.rb) |
| `Assinafy::ApiError.new`, `.from_response`, `#status_code`, `#response_data`, `#error_name`, `#error_code`, `#rate_limit`, `#retry_after` | Construct/read an API response error, including its rate-limit headers. | [`errors.rb`](../lib/assinafy/errors.rb) |
| `Assinafy::ValidationError.new`, `#errors`; `Assinafy::NetworkError` | Represent caller-side validation and transport failures. | [`errors.rb`](../lib/assinafy/errors.rb) |
| `Assinafy::OAuthError.new`, `.from_response`, `#error`, `#error_description` | Represent an OAuth endpoint failure; subclasses `ApiError`, so existing rescue clauses keep working. | [`errors.rb`](../lib/assinafy/errors.rb) |
| `Assinafy::OAuth.generate_code_verifier`, `.code_challenge`, `.generate_state`, `.normalize_scope`, `.validate_code_verifier!`, `.https_uri!`, `.authorization_url` | Build the PKCE pair, CSRF state, and authorization URL for the browser half of the OAuth flow. Validate HTTPS endpoints locally. | [`oauth.rb`](../lib/assinafy/oauth.rb) |
| `Assinafy::OAuth::AUTHORIZATION_SERVER`, `::AUTHORIZATION_SERVER_METADATA_URL`, `::AUTHORIZATION_ENDPOINT`, `::CODE_CHALLENGE_METHOD`, `::SCOPES` | Published authorization-server endpoints and scopes. | [`oauth.rb`](../lib/assinafy/oauth.rb) |
| `AssignmentResource::VERIFICATION_METHODS`, `::HOSTED_VERIFICATION_METHODS`, `::NOTIFICATION_METHODS` | The signer verification (`Email`, `Whatsapp`, `DigitalCertificate`, `IdDocumentFaceMatchBasic`) and notification (`Email`, `Whatsapp`) enums, validated locally by `build_payload`. | [`assignment_resource.rb`](../lib/assinafy/resources/assignment_resource.rb) |
| `Assinafy::Utils.handle_assinafy_response`, `.clean_params`, `.query_params`, `.body_params`, `.require_email`, `.require_expiration`, `.require_credit_ceiling` | Internal public helpers used by resources for envelope and parameter normalization; applications should prefer resource methods. | [`utils.rb`](../lib/assinafy/utils.rb) |
| `Assinafy::NullLogger#debug`, `#info`, `#warn`, `#error`, `#fatal`, `#unknown` | Internal no-op logger methods used when no logger is configured. | [`null_logger.rb`](../lib/assinafy/null_logger.rb) |
| `Assinafy::VERSION` | Published SDK version constant. | [`version.rb`](../lib/assinafy/version.rb) |
| `Assinafy::USER_AGENT` | Version-derived `Assinafy-Ruby-SDK/v[VERSION]` request identifier. | [`version.rb`](../lib/assinafy/version.rb) |

`ScheduledSendResource.require_send_at` validates the delivery window and returns a Time;
`.scheduled_expiration` validates a deadline against it and returns zoned ISO 8601. Resources use these helpers
before scheduling; callers normally use `assignments.schedule` or `envelopes.schedule`.

## Request and response examples

The resource methods linked above include request and response examples in their YARD documentation.
The schema catalog below describes the published response objects and their nested properties.

### Local inputs and return values

These helpers run locally. Setting configuration values affects clients built from the updated configuration.

```ruby
config = Assinafy::Configuration.new
config.base_url = 'https://api.assinafy.com.br/v1/'
config.timeout = '45'
[config.base_url, config.timeout] # => ["https://api.assinafy.com.br/v1", 45]

verifier = Assinafy::OAuth.generate_code_verifier
Assinafy::OAuth.validate_code_verifier!(verifier) == verifier # => true
Assinafy::OAuth.https_uri!('https://app.example.com/callback', 'redirect_uri').host # => "app.example.com"

Assinafy::Utils.clean_params(active: false, name: nil) # => { active: false }
Assinafy::Utils.query_params(per_page: 5)              # => { "per-page" => 5 }
Assinafy::Utils.body_params(verification_code: '123456') # => { "verification-code" => "123456" }
Assinafy::Utils.handle_assinafy_response('status' => 200, 'data' => { 'id' => 'doc' })
# => { "id" => "doc" }

body = { 'status' => 409, 'code' => 'ContractChanged', 'message' => 'Read the current terms' }
error = Assinafy::ApiError.from_response(409, body)
[error.status_code, error.error_code] # => [409, "ContractChanged"]
oauth_error = Assinafy::OAuthError.from_response(400, 'error' => 'invalid_grant')
oauth_error.error # => "invalid_grant"
Assinafy::ValidationError.new('Invalid step', { step: 0 }).errors # => { step: 0 }
Assinafy::Error.new('Processing failed', { document_id: 'doc' }).context # => { document_id: "doc" }
```

For [signed webhook deliveries](GUIDE.md#7-receive-webhooks), authenticate the raw bytes before parsing.
Use a separate verifier for a gateway that supplies its own hex signature.

```ruby
verifier = Assinafy::Support::WebhookVerifier.new(endpoint_secret)
raise 'Invalid delivery' unless verifier.verify_delivery(raw_body, headers)
event = verifier.extract_event(raw_body)
# For a document_uploaded event with no extra parameters
verifier.event_type(event)           # => "document_uploaded"
verifier.event_payload(event)        # => [] or nil
verifier.event_object(event)['type'] # => "Document"
verifier.event_subject(event)['type'] # => "User" for an upload by a user
verifier.event_data(event)           # => [] for an empty array, the document for nil
```

## Schema catalog

All 77 published schemas are listed below. `*` marks required properties. Nested fields are listed with dot notation; links identify reusable schemas. Examples use placeholder contacts.

### Account

A workspace account (organization).

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string |  Example: `"account"`. |
| `id` | string |  Example: `"id-example"`. |
| `name` | string |  Example: `"Acme Inc."`. |
| `primary_color` | string or null |  Example: `"aabbcc"`. |
| `secondary_color` | string or null |  Example: `"112233"`. |
| `notification_sender_type` | string (`"User"`, `"Account"`) |  Example: `"User"`. |
| `require_mfa` | boolean | Whether the workspace requires two-factor authentication of its members' logins in the dashboard and in Assinafy's own apps (an owner's setting: `PUT /v1/accounts/{accountId}`). API keys and other applications' OAuth tokens are not affected. Example: `false`. |
| `roles` | Array<string> |  Example: `["owner"]`. |
| `is_delete_allowed` | boolean |  Example: `true`. |
| `limits` | object { `webhook_endpoints`: integer } | Limits of the workspace's current plan. Returned only by `GET /v1/accounts/{accountId}`, not in account lists. More keys may be added. |
| `limits.webhook_endpoints` | integer | How many webhook endpoints the workspace can have: `1`, or `3` with the Multiple Webhooks feature. Creating one past the limit returns `403`. Example: `1`. |
| `signing_features` | object { `DigitalCertificate*`: boolean; `VerificationIdDocumentFaceMatchBasic*`: boolean; `WhatsappNotification*`: boolean; `Embed*`: boolean; `Teams*`: boolean } | Only with `?expand=signing_features` on `GET /v1/accounts/{accountId}`: which signing features the workspace's subscription includes now (its plan's and any granted to it), so a client offers only the identity checks, notices, embedded signing and teams it can use. `DigitalCertificate` and `VerificationIdDocumentFaceMatchBasic` gate the `DigitalCertificate` and `IdDocumentFaceMatchBasic` verification methods, `WhatsappNotification` the `Whatsapp` notification method (and so the `Whatsapp` verification method). `false` means creating an assignment, or a document from a template, with that method (or estimating its cost) answers `403`. `Embed` gates embedded signing: with `false`, the embed origins endpoints, `"embedded": true` on a signer and minting an embed session answer `403` with code `PlanRestricted`. `true` is not a promise: credits, the assignment's own rules (a `DigitalCertificate` signer needs a `virtual` assignment) and a change of plan still apply. Requires the `account:read` OAuth scope. |
| `signing_features.DigitalCertificate` * | boolean | Signing with the signer's own ICP-Brasil certificate. Example: `true`. |
| `signing_features.VerificationIdDocumentFaceMatchBasic` * | boolean | Identity check by ID document and face match. Example: `false`. |
| `signing_features.WhatsappNotification` * | boolean | Sending signature requests by WhatsApp. Example: `true`. |
| `signing_features.Embed` * | boolean | Embedded signing: the signing screen inside your own app (see **Embedded Signing Guide**). Example: `false`. |
| `signing_features.Teams` * | boolean | Teams (see **Teams**): without it, creating or changing a team, adding members and filing under one answer `403` with code `PlanRestricted`. Example: `false`. |
| `created_at` | string (format: date-time) |  Example: `"2026-06-03T03:54:16Z"`. |

### AccountIdentity

The person or company behind a workspace: CPF or CNPJ, legal name, address and contact.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string |  |
| `id` | string or null | Identity ID. `null`, as every identity field, until an identity is saved. Example: `"c1a"`. |
| `taxpayer_id` | string or null | CPF (11 digits) or CNPJ (14 chars, may be alphanumeric). Example: `"00000000000"`. |
| `name` | string or null |  Example: `"Clínica Sorriso"`. |
| `phone_number` | string or null |  Example: `"00000000000"`. |
| `email` | string or null (format: email) |  Example: `"contact@example.com"`. |
| `municipal_inscription` | string or null |  Example: `"123456"`. |
| `state_inscription` | string or null |  Example: `"ISENTO"`. |
| `company` | string or null |  Example: `"Clínica Sorriso LTDA"`. |
| `address` | [`AccountIdentityAddress`](#accountidentityaddress) |  |
| `created_at` | string or null (format: date-time) | Null until a profile exists. Example: `"2026-06-03T03:54:16Z"`. |
| `updated_at` | string or null (format: date-time) |  Example: `"2026-06-03T03:54:16Z"`. |

### AccountIdentityAddress

The address of the person or company behind a workspace.

| Property | Type | Description |
| --- | --- | --- |
| `line1` | string or null |  Example: `"Av. Paulista"`. |
| `line2` | string or null |  Example: `"Sala 201"`. |
| `house_number` | string or null |  Example: `"150"`. |
| `neighborhood` | string or null |  Example: `"Centro"`. |
| `city` | string or null |  Example: `"São Paulo"`. |
| `state` | string or null |  Example: `"SP"`. |
| `postal_code` | string or null |  Example: `"01310000"`. |

### AccountTheme

An account's branding theme.

| Property | Type | Description |
| --- | --- | --- |
| `account_name` | string |  Example: `"Account Name"`. |
| `primary_color` | string | Button background: hex color without leading `#`. The platform default when the account set none. Example: `"aabbcc"`. |
| `secondary_color` | string | Button text: hex color without leading `#`. The platform default when the account set none. Example: `"ffffff"`. |
| `logo` | string or null | Absolute URL of the logo for the caller: `/v1/accounts/{accountId}/logo` for workspace members, `/v1/sign/logo` (append `signer-access-code`) for signers. `null` when the account has no logo. Example: `"https://api.assinafy.com.br/v1/accounts/1a/logo"`. |

### AccountUsage

The workspace's plan and what is left of it.

| Property | Type | Description |
| --- | --- | --- |
| `plan` | string or null | The plan's name. `null` when the subscription has no plan or its plan was retired. Example: `"Pro"`. |
| `type` | string (`"plan"`, `"custom_contract"`) | `plan` (standard) or `custom_contract` (enterprise via user contract). Example: `"plan"`. |
| `documents_renewal_date` | string or null (format: date) | When the document allowance next renews. On a custom contract, the next boundary of the contract's billing day. `null` while the subscription awaits its first payment, or on a contract with no billing day. Example: `"2026-12-01"`. |
| `balances` | object { `documents`: [`Balance`](#balance); `credits`: [`Balance`](#balance) } | Document and credit balances. |
| `balances.documents` | [`Balance`](#balance) |  |
| `balances.credits` | [`Balance`](#balance) |  |
| `features` | Array<[`Feature`](#feature)> | The features the subscription includes. |

### Assignment

A request for signers to sign a document.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string |  Example: `"assignment"`. |
| `id` | string |  Example: `"id-example"`. |
| `document_id` | string or null | The document this assignment belongs to. `null` only if the document was deleted. Example: `"document-id-example"`. |
| `created_at` | string (format: date-time) |  Example: `"2026-06-03T03:54:16Z"`. |
| `sender_email` | string or null (format: email) | Email of the user who sent the document; null once that user has deleted their account. Example: `"sender@example.com"`. |
| `method` | string (`"virtual"`, `"collect"`) |  Example: `"virtual"`. |
| `expires_at` | string or null (format: date-time) |  Example: `null`. |
| `message` | string or null |  |
| `signers` | Array<[`AssignmentSigner`](#assignmentsigner)> |  |
| `copy_receivers` | Array<[`Signer`](#signer)> |  |
| `items` | Array<[`AssignmentItem`](#assignmentitem)> |  |
| `summary` | [`AssignmentSummary`](#assignmentsummary) |  |
| `signing_urls` | Array<[`SigningUrl`](#signingurl)> | Left out for a read-only member and in what a signer reads. |
| `hide_signers` | boolean (`true`) | Only on an assignment sent with `hide_signers`: its signers are hidden from each other. A signer's code then reads only their own entries in `signers`, `copy_receivers` and `summary.signers`. |
| `hide_signer_count` | boolean (`true`) | Only on an assignment sent with `hide_signer_count`: a signer's code reads a `summary` that counts only them and a `step` of 1. |

### AssignmentItem

| Property | Type | Description |
| --- | --- | --- |
| `id` | string |  |
| `page` | [`DocumentPage`](#documentpage) or null |  |
| `signer` | [`Signer`](#signer) or null | Signer responsible for this item; `null` once their contact is deleted. |
| `field` | [`Field`](#field) or null | Field definition associated with the item, with the name and required flag the document was sent with (`field_name` and `field_required` on Create assignment), when it was. |
| `field_name` | string or null | The name this document gave the field, already in `field.name`; `null` when it has the field's own name. |
| `display_settings` | [`StoredDisplaySettings`](#storeddisplaysettings) |  |
| `value` | [`FieldValue`](#fieldvalue) | Captured value when completed, as the signer's page sent it; `null` until then. Text for most fields, a boolean for a `checkbox`; a number stays one when sent as one, and only a `signature` or `initial` can hold a list or an object. A signature date the API fills in is its text, and a `virtual` signature reads `SIGNED`. |
| `completed` | boolean |  |

### AssignmentSigner

A signer within an assignment: the base Signer plus per-assignment verification/notification details.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | Present in single-resource responses. Example: `"signer"`. |
| `id` | string |  Example: `"id-example"`. |
| `full_name` | string |  Example: `"John Signer"`. |
| `email` | string or null (format: email) |  Example: `"contact@example.com"`. |
| `whatsapp_phone_number` | string or null | E.164 format; normalized on save. A number written with `+` is read with the country code it names first, and as Brazilian if it isn't valid there; one without `+` is read as a Brazilian area code and number first. Example: `"00000000000"`. |
| `government_id` | string or null | Signer's normalized CPF (11 digits) or CNPJ (14 characters; may be alphanumeric). Example: `"00000000000"`. |
| `has_accepted_terms` | boolean |  Example: `false`. |
| `language` | string or null (`"pt-BR"`, `"en"`) | The language the signer chose on the signing page, kept for their later signature requests in the workspace and for the e-mails sent to them. `null` until they choose one: their e-mails are then in Brazilian Portuguese. Example: `null`. |
| `verification_method` | string or null |  Example: `"Email"`. |
| `notification_methods` | Array<string> or null |  Example: `["Email"]`. |
| `step` | integer or null | Sequential signing step (defaults to 1). Example: `1`. |
| `notified` | boolean or null |  |
| `identity_verification_status` | string or null (`"Pending"`, `"InReview"`, `"Approved"`, `"Declined"`, `"Expired"`, `"Abandoned"`) | Latest identity-document verification status; `InReview` means the account must decide it before the document can be certificated. Example: `"InReview"`. |
| `completed` | boolean or null | Only present in account-owner contexts. |
| `notification_history` | Array<[`NotificationHistoryEntry`](#notificationhistoryentry)> or null | Per-channel delivery history for this signer (email + WhatsApp), most-recent send order. |

### AssignmentSummary

| Property | Type | Description |
| --- | --- | --- |
| `signer_count` | integer |  |
| `completed_count` | integer |  |
| `signers` | Array<[`Signer`](#signer) plus object { `completed`: boolean }> |  |

### AuthAccount

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string |  Example: `"account"`. |
| `id` | string |  Example: `"id-example"`. |
| `name` | string |  Example: `"JS"`. |
| `primary_color` | string or null |  |
| `secondary_color` | string or null |  |
| `notification_sender_type` | string (`"User"`, `"Account"`) |  Example: `"User"`. |
| `require_mfa` | boolean | Whether the workspace requires two-factor authentication of its members' logins in the dashboard and in Assinafy's own apps (an owner's setting: `PUT /v1/accounts/{accountId}`). API keys and other applications' OAuth tokens are not affected. Example: `false`. |
| `roles` | Array<string> |  Example: `["owner"]`. |
| `is_delete_allowed` | boolean |  Example: `true`. |
| `created_at` | string (format: date-time) |  Example: `"2023-03-03T11:51:34Z"`. |

### AuthSession

A JWT access token plus the authenticated user and the accounts they belong to.

| Property | Type | Description |
| --- | --- | --- |
| `access_token` * | string |  Example: `"eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9..."`. |
| `user` * | [`AuthUser`](#authuser) |  |
| `accounts` * | Array<[`AuthAccount`](#authaccount)> |  |

### AuthUser

| Property | Type | Description |
| --- | --- | --- |
| `id` | string |  Example: `"bgjazeo5r9v2lq7l36dx48np"`. |
| `name` | string |  Example: `"John Smith"`. |
| `email` | string (format: email) |  Example: `"example@example.com"`. |
| `telephone` | string or null |  Example: `"17989206641"`. |
| `government_id` | string or null |  Example: `"00000000000"`. |
| `is_email_verified` | boolean |  Example: `false`. |
| `has_accepted_terms` | boolean |  Example: `true`. |
| `language` | string or null (`"pt-BR"`, `"en"`) | The language the user chose for messages, e-mails and app push alerts. `null` until they choose one: each request is then answered in the language of its `Accept-Language` header (see **Language** in the introduction). Example: `"en"`. |
| `is_password_set` | boolean |  Example: `true`. |
| `is_mfa_enabled` | boolean |  Example: `false`. |
| `created_at` | string (format: date-time) |  Example: `"2023-03-03T11:51:34Z"`. |
| `to_be_deleted_at` | string or null (format: date-time) |  Example: `null`. |

### Balance

A document or credit balance for the current billing cycle.

| Property | Type | Description |
| --- | --- | --- |
| `balance` | number or null | Remaining quantity; null for unlimited. Example: `100`. |
| `limit` | number or null | Allowance per cycle/pool; null when not cycle-limited or unlimited. Example: `100`. |
| `spent` | number | Quantity consumed in the current cycle, without what came back from sends whose file could not be processed. Credits: documents past the plan's, notifications, digital certificate signatures and identity document verifications. Example: `0`. |

### CostEstimate

Cost breakdown for an assignment plus current account balances. `credits` is the sum of `breakdown` (notifications, digital-certificate signatures and identity checks). `total_credits` is what the send will take from the credit balance: `credits`, plus `extra_document_cost` when `needs_extra_document` is true. The extra document is not a `breakdown` line.

| Property | Type | Description |
| --- | --- | --- |
| `documents` * | integer | Documents consumed: 1, for an assignment as for an envelope, whatever its documents. Example: `1`. |
| `credits` * | number | Sum of the `breakdown` costs: notifications, digital-certificate signatures and identity checks. Does not include the extra document. Example: `0.9`. |
| `needs_extra_document` * | boolean | True when the plan's document allowance is exhausted and an extra document will be charged from credits. Example: `true`. |
| `extra_document_cost` * | number | Credits for one extra document. Charged only when `needs_extra_document` is true. Example: `1`. |
| `total_credits` * | number | Credits the send will consume: `credits`, plus `extra_document_cost` when `needs_extra_document` is true. Example: `1.9`. |
| `breakdown` * | Array<[`CostEstimateBreakdownItem`](#costestimatebreakdownitem)> |  |
| `document_balance` * | number or null | Documents left in the plan. `null` when the account's documents are not limited. Example: `0`. |
| `credit_balance` * | number or null | Credits available. `null` when the account's credits are not limited. Example: `10`. |
| `has_sufficient_resources` * | boolean | Whether creating it would pass its balance checks now: the checks creation itself makes, so a contract that allows overage passes with a low `document_balance` or `credit_balance`. Example: `true`. |
| `blocking_reason` * | string or null (`"PendingPayment"`, `"InsufficientDocuments"`, `"InsufficientCredits"`) |  Example: `null`. |
| `message` * | string or null |  |

### CostEstimateBreakdownItem

| Property | Type | Description |
| --- | --- | --- |
| `code` | string |  Example: `"NotificationWhatsapp"`. |
| `name` | string |  Example: `"Whatsapp Notification"`. |
| `cost` | number |  Example: `0.9`. |
| `quantity` | integer |  Example: `2`. |
| `unit_cost` | number |  Example: `0.45`. |

### DisplaySettings

A field placement rectangle on a document page. Geometry values are pixels in Assinafy's 150-DPI page image, measured from the upper-left corner. Clients must keep the rectangle within the selected page's width and height; the API does not clamp out-of-bounds values. Send it as an object: text holding a JSON object is read as that object, and any other text (a list, a number, other text, or an object whose `left`, `top`, `width`, `height` or `fontSize` is too large to stamp: `1e400` as a number or as text, or values whose sum overflows) answers `400` (`Give display_settings as an object.`).

| Property | Type | Description |
| --- | --- | --- |
| `left` * | number (format: float) (min: 0) | Horizontal distance from the page's left edge, in page-image pixels. Example: `69`. |
| `top` * | number (format: float) (min: 0) | Vertical distance from the page's top edge, in page-image pixels. Example: `282`. |
| `width` * | number (format: float) (greater than: 0) | Width of the placement rectangle, in page-image pixels. Example: `421`. |
| `height` * | number (format: float) (greater than: 0) | Height of the placement rectangle, in page-image pixels. Example: `45.86`. |
| `fontFamily` | string | Font-family presentation metadata. Example: `"Arial"`. |
| `fontSize` * | number (format: float) (greater than: 0) | Font size in the 150-DPI page-image coordinate system. Example: `22`. |
| `backgroundColor` | string | CSS-compatible background-color presentation metadata. Example: `"#D5EBFF"`. |

### Document

A document and its current lifecycle state.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | Present in single-resource responses. Example: `"document"`. |
| `id` | string |  Example: `"id-example"`. |
| `account_id` | string |  Example: `"account-id-example"`. |
| `template_id` | string or null |  Example: `null`. |
| `team_id` | string or null | The team the document is filed under; `null` when everyone in the workspace sees it. Left out for a signer's access code. Example: `null`. |
| `name` | string |  Example: `"document.pdf"`. |
| `status` | string | Status code — see GET /v1/documents/statuses. Example: `"metadata_ready"`. |
| `artifacts` | object { `original*`: string (format: uri); `thumbnail`: string (format: uri); `certificated`: string (format: uri); `certificate-page`: string (format: uri); `pades`: string (format: uri); `bundle`: string (format: uri) } | Artifact download URLs keyed by name. Always `original`, plus `thumbnail` once one exists. A certificated document also carries `certificated`, `certificate-page` and `bundle`, and `pades` when it was signed with a digital certificate — the PAdES version holds the signers' ICP-Brasil signatures, which certification flattens out of the certificated PDF. |
| `artifacts.original` * | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/download/original"`. |
| `artifacts.thumbnail` | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/thumbnail"`. |
| `artifacts.certificated` | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/download/certificated"`. |
| `artifacts.certificate-page` | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/download/certificate-page"`. |
| `artifacts.pades` | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/download/pades"`. |
| `artifacts.bundle` | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/download/bundle"`. |
| `is_closed` | boolean |  Example: `false`. |
| `signing_url` | string |  Example: `"https://api.assinafy.com.br/v1/sign/doc1"`. |
| `verification_code` | string or null | The code printed on the certificate page. Anyone can check it with `GET /v1/documents/{verification_code}/verify` or on `verification_url`. `null` until the document is `certificated`, and on documents certificated before verification codes existed. Example: `"verification-code-example"`. |
| `verification_url` | string or null (format: uri) | The public verification page for this document. `null` until the document is `certificated`. Example: `"https://www.assinafy.com.br/verificador/a3f1c9e07b2d4e8f9a6c5b1d0e7f3a2c9b8d4e6f"`. |
| `decline_reason` | string or null |  Example: `null`. |
| `declined_by` | [`Signer`](#signer) or null |  |
| `tags` | Array<object { `id`: string; `name`: string; `color`: string or null }> | The workspace's labels on the document. Always empty when the signer reads it with their code. |
| `tags[].id` | string |  |
| `tags[].name` | string |  |
| `tags[].color` | string or null | 6-char hex without leading #. Example: `"ff8800"`. |
| `assignment` | [`Assignment`](#assignment) or null | The document's assignment, or `null` before one is created. The server decides when it is included, whatever `expand` the request sends: the document list, `GET /v1/documents/{documentId}`, the signer's document list and document creation from a template always include it; `/documents/search` and the upload response never do. Only the rename, cancel and team-move responses follow `?expand=assignment`. |
| `pages` | Array<[`DocumentPage`](#documentpage)> | The document's pages. Included on the same responses as `assignment`, and also on the upload response. |
| `awaiting_certification` | boolean | Only on `GET /v1/accounts/{accountId}/documents/search?expand=awaiting_certification`, not in other document lists or webhooks: whether everyone has signed and the document only waits to be certificated. Its `status` is still `pending_signature` then, and becomes `certificating` when the certification starts. Example: `false`. |
| `envelope_id` | string or null | Only on `GET /v1/documents/{documentId}?expand=envelope_id` read by the workspace, not in document lists or webhooks, so their payloads keep their shape: the envelope this document is in, or `null` for a document sent on its own, taken out of its envelope, or whose envelope was deleted. Example: `null`. |
| `envelope` | object or null { `id*`: string; `name*`: string } | Only on `GET /v1/documents/{documentId}?expand=envelope` read by the workspace and `GET /v1/sign?expand=envelope` or `GET /v1/signers/{signerId}/document?expand=envelope` read with the signer's code, not in document lists or webhooks: the envelope this document is in, or `null` for a document sent on its own, taken out of its envelope, or whose envelope was deleted. The signer's reads name the envelope their code belongs to even when the code's own document was taken out, since the code still reaches the rest. |
| `envelope.id` * | string |  Example: `"id-example"`. |
| `envelope.name` * | string |  Example: `"Contrato de prestação de serviços"`. |
| `has_contract` | boolean | Only on `GET /v1/documents/{documentId}` read by the workspace, while the environment has contract tracking on: not with a signer's access code, not in document lists or webhooks, and left out when the lookup fails, so a missing key means unknown. Whether `GET /v1/accounts/{accountId}/documents/{documentId}/contract` answers with contract terms, the document's own or those of a contract it amends whose document still exists, so a page can lay out the contract section before reading it. Example: `true`. |
| `created_at` | string (format: date-time) |  Example: `"2026-06-03T03:54:16Z"`. |
| `updated_at` | string (format: date-time) |  Example: `"2026-06-03T03:54:16Z"`. |

### DocumentActivity

A document activity event.

| Property | Type | Description |
| --- | --- | --- |
| `id` | integer |  Example: `4`. |
| `event` | string | Event type code. Example: `"assignment_created"`. |
| `message` | string |  Example: `"Assignment created by John Smith."`. |
| `payload` | object or Array<any> or null; additional values: any (max items: 0) | `[]` for the events that record nothing (`document_uploaded`, `document_metadata_ready`, `document_prepared`). Otherwise an event-specific snapshot taken when the event happened, with the same keys as the webhook of that event (see **Webhook Payloads**). The common ones: `user_name` (`assignment_created`, `user_rejected_document`); `signer_full_name` (every `signer_*` and `signature_*` event); `signer_email`, `signer_whatsapp_phone_number` and `notification_method` (the `signature_*` events); `reviewer_name` (identity review decisions); `error_message` (`document_processing_failed`). `message` already carries the actor's name, translated, so clients can show it as is. A `*_at` key inside the payload is returned as an ISO 8601 string here, as in every API response, but as a Unix integer in webhook bodies. |
| `origin` | object or null { `ip`: string or null; `location`: object { `city`: string; `region`: string; `region_code`: string; `postal_code`: string; `country`: string; `continent`: string; `latitude`: string; `longitude`: string; `timezone`: string; `metro_code`: string }; `user-agent`: string } | Request origin when available. |
| `origin.ip` | string or null | `null` when the request carried no client address. Example: `"172.19.0.1"`. |
| `origin.location` | object { `city`: string; `region`: string; `region_code`: string; `postal_code`: string; `country`: string; `continent`: string; `latitude`: string; `longitude`: string; `timezone`: string; `metro_code`: string } | Where the address is, when known: any of the keys below. |
| `origin.location.city` | string |  Example: `"Florianópolis"`. |
| `origin.location.region` | string |  Example: `"Santa Catarina"`. |
| `origin.location.region_code` | string |  Example: `"SC"`. |
| `origin.location.postal_code` | string |  Example: `"88000-000"`. |
| `origin.location.country` | string |  Example: `"BR"`. |
| `origin.location.continent` | string |  Example: `"SA"`. |
| `origin.location.latitude` | string |  Example: `"-27.59"`. |
| `origin.location.longitude` | string |  Example: `"-48.54"`. |
| `origin.location.timezone` | string |  Example: `"America/Sao_Paulo"`. |
| `origin.location.metro_code` | string |  Example: `"807"`. |
| `origin.user-agent` | string |  |
| `created_at` | string (format: date-time) |  Example: `"2022-07-19T19:28:13Z"`. |

### DocumentContract

The contract terms tracked on a document. Every key below is always present, `null` when it holds no value, except `resource`, `document` and `amendments`, which depend on the response.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | On a response that is this contract alone; list items carry none. Example: `"document_contract"`. |
| `document_id` * | string |  Example: `"document-id-example"`. |
| `status` * | string (`"draft"`, `"active"`, `"expired"`, `"terminated"`) |  Example: `"active"`. |
| `counterparty_name` * | string or null |  Example: `"Acme Ltda"`. |
| `counterparty_taxpayer_id` * | string or null | CPF or CNPJ, digits only. Example: `"11222333000181"`. |
| `value` * | number or null | Two decimal places at most. Example: `120000.5`. |
| `currency` * | string or null | ISO 4217 code; `BRL` when a value is sent without one. Example: `"BRL"`. |
| `start_date` * | string or null (format: date) |  Example: `"2026-11-01"`. |
| `end_date` * | string or null (format: date) |  Example: `"2027-10-31"`. |
| `auto_renew` * | boolean |  Example: `true`. |
| `renewal_term_months` * | integer or null |  Example: `12`. |
| `notice_period_days` * | integer or null |  Example: `30`. |
| `term` * | integer | Starts at 1; steps on every renewal, and when `end_date` is set for the first time on stored terms or moved later, except by a termination. Example: `1`. |
| `owner_id` * | string or null | ID of the workspace member who owns the contract. When the owner is no longer a member of the workspace (removed, left, or deleted with their account), the hourly run hands the contract to the first owner who is still an active member, or leaves it without one; an inactive member stays the owner. The contract's e-mails (renewal notice, expiring, expired, renewed) go to the first of the owner and the document's creator who is an active member, as that member's notification preferences allow. Example: `"d6zqpbyog2v3xvxerwn8la94"`. |
| `metadata` * | object or null; additional values: string | Up to 50 keys of your own, each holding text of at most 500 characters; `null` when there are none. Values come back exactly as sent. A key ending in `_at`, or `stuck_since`, cannot hold a number. Example: `{"crm_stage":"won"}`. |
| `external_references` * | Array<object { `system*`: string; `id*`: string }> | IDs outside systems use for this contract, ordered by system and id (the answer to a write that sends them lists them in the order sent); `[]` when there are none. |
| `external_references[].system` * | string |  Example: `"hubspot"`. |
| `external_references[].id` * | string |  Example: `"98765"`. |
| `document` | [`Document`](#document) | Only with `expand=document`: the document the terms are tracked on. |
| `amendments` | Array<[`DocumentContractAmendment`](#documentcontractamendment)> | Only on the contract read and the related read (`GET …/contract`, `GET …/contract/related`), never on the list or on the answer to a write, renewal or termination: the documents that amend, renew or terminate this contract, the applied ones first by `number`, then the pending ones. Those of a team the member does not see are left out. |
| `created_at` * | string (format: date-time) |  Example: `"2026-10-23T12:00:00Z"`. |
| `updated_at` * | string (format: date-time) |  Example: `"2026-10-23T12:00:00Z"`. |

### DocumentContractAmendment

A document that amends, renews or terminates a contract: its link and the terms it changes. The parent's terms take the delta once this document is certificated; until then the parent is untouched. Every key below is always present, `null` when it holds no value, except `resource`.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | On a response that is this amendment alone; the entries of a contract's `amendments` carry none. Example: `"document_contract_amendment"`. |
| `document_id` * | string | This document, the instrument. Example: `"document-id-example"`. |
| `document_name` * | string | This document's name. Example: `"Aditivo 1 - Contrato de prestação de serviços.pdf"`. |
| `parent_document_id` * | string | The contract document whose terms change. Example: `"parent-document-id-example"`. |
| `relation_type` * | string (`"amendment"`, `"renewal"`, `"termination"`) |  Example: `"amendment"`. |
| `number` * | integer or null | Position among the parent's applied amendments by signing date; `null` while pending. Example: `1`. |
| `status` * | string (`"pending"`, `"applied"`) | `applied` once the delta moved the parent's terms. Example: `"pending"`. |
| `document_status` * | string | This document's own status, so a declined, cancelled or expired instrument shows as such. An instrument applies only while its document is `certificated`: one whose document reads `failed` after it was signed waits, with no `apply_error`, until it is certificated again, and then applies in its place in the signing order. Example: `"pending_signature"`. |
| `apply_error` * | string or null | Why a signed instrument has not applied yet, retried every hour: the workspace's plan does not include contract tracking (it applies on the first run after the plan returns), the parent would not take the delta, an instrument signed before this one has not applied yet, one signed after it has already applied (this one then stays blocked: unlink it, and record what it still changes on a new instrument), or an unexpected failure. |
| `currency` * | string or null | The currency of the amounts in `terms` and `changes`. Once applied, the contract's currency at that moment, kept whatever the contract moves to later. While pending (and for an instrument applied before this was kept), the one this instrument moves the contract to, otherwise the contract's. `null` when neither has one. Example: `"BRL"`. |
| `terms` * | object or null { `value`: number or string; `currency`: string; `start_date`: string (format: date); `end_date`: string (format: date); `auto_renew`: boolean or integer or string; `renewal_term_months`: integer or string; `notice_period_days`: integer or string; `counterparty_name`: string; `counterparty_taxpayer_id`: string or integer; `metadata`: object or Array<any>; additional values: string or number or boolean or null (max items: 0) } | The delta: only the terms this instrument changes; `null` when it changes none (a termination on the day it is signed). Each comes back as it was sent, a number or a boolean sent as text too. Example: `{"value": 130000, "end_date": "2028-06-30"}`. |
| `terms.value` | number or string |  |
| `terms.currency` | string |  |
| `terms.start_date` | string (format: date) |  |
| `terms.end_date` | string (format: date) |  |
| `terms.auto_renew` | boolean or integer or string |  |
| `terms.renewal_term_months` | integer or string |  |
| `terms.notice_period_days` | integer or string |  |
| `terms.counterparty_name` | string |  |
| `terms.counterparty_taxpayer_id` | string or integer |  |
| `terms.metadata` | object or Array<any>; additional values: string or number or boolean or null (max items: 0) | As sent, a key to remove with `null`; `[]` when the link empties them. |
| `changes` * | object or null; additional values: object { `from*`: string or number or boolean or object or null; `to*`: string or number or boolean or object or null } | Every parent field the roll-up moves, as `{from, to}`: a preview while pending, the record once applied; `null` when it moves none. Example: `{"value": {"from": 120000.5, "to": 130000}, "end_date": {"from": "2027-10-31", "to": "2028-06-30"}, "term": {"from": 1, "to": 2}}`. |
| `applied_at` * | string or null (format: date-time) |  |
| `created_at` * | string (format: date-time) |  Example: `"2026-10-23T12:00:00Z"`. |
| `updated_at` * | string (format: date-time) |  Example: `"2026-10-23T12:00:00Z"`. |

### DocumentContractInput

Every attribute is optional and only the ones sent change. `null` clears an attribute, except `auto_renew` (back to `false`) and `currency` (back to `BRL` while a `value` is set); `status` does not accept `null`. An `end_date` moved later, or set where there was none, starts a new `term`.

| Property | Type | Description |
| --- | --- | --- |
| `status` | string (`"draft"`, `"active"`, `"expired"`, `"terminated"`) | On creation any status, so a contract that ended before it was tracked is registered as it ended: `expired` needs an `end_date` in the past, `terminated` its `end_date`; neither is walked by the lifecycle. Afterwards only `draft` or `active` (a contract in force never goes back to `draft`): `expired` and `terminated` are set by the lifecycle and the terminate endpoint; an expired contract is reopened by renewing it or by moving its `end_date` to today or later; a terminated one stays terminated. Left out on creation: `active`. |
| `counterparty_name` | string or null (max length: 255) | Emoji are kept. |
| `counterparty_taxpayer_id` | string or null | A valid CPF or CNPJ, formatted or not. |
| `value` | number or null (min: 0) (max: 9999999999999.99) | Two decimal places at most. |
| `currency` | string or null | Three letters, such as `BRL` or `USD`, stored in capitals; `BRL` when a `value` is set without one. Example: `"BRL"`. |
| `start_date` | string or null (format: date) | `YYYY-MM-DD`, from the year 1000. |
| `end_date` | string or null (format: date) | `YYYY-MM-DD`, on or after `start_date`. |
| `auto_renew` | boolean or null | Whether the hourly run starts the next term the day after `end_date`, by `renewal_term_months`, instead of expiring the contract. |
| `renewal_term_months` | integer or null (min: 1) (max: 600) | How far a renewal by the term moves `end_date`; 12 when unset. |
| `notice_period_days` | integer or null (min: 0) (max: 3650) | Days before `end_date` the notice period starts (`document_contract_renewal_notice`); none when unset. |
| `owner_id` | string or null | An active member of this workspace. |
| `metadata` | object or null; additional values: string (max length: 500) | Your own fields: up to 50 keys of 1 to 40 letters, digits, `_`, `-` or `.`, each holding plain text of at most 500 characters; no number under a key ending in `_at`, or `stuck_since`. |
| `external_references` | Array<object { `system*`: string (max length: 64); `id*`: string (max length: 255) }> or null (max items: 20) | Replaces the whole list; `[]` or `null` clears it. Two items whose `system` and `id` compare equal case aside are one reference (the first sent is kept); a pair the database takes for one beyond that (accents, `ß` and `ss`) answers `400`. |
| `external_references[].system` * | string (max length: 64) | Letters, digits, `_`, `-` and `.`; stored in lower case. Example: `"hubspot"`. |
| `external_references[].id` * | string (max length: 255) | Kept as sent; must not contain emoji or other 4-byte characters. Example: `"98765"`. |
| `parent_document_id` | string or null | Links the document as an amendment of this contract document, or of any document in its family (resolved to the root); `null` unlinks a pending amendment. With it, the other attributes are the terms the instrument changes, not terms of its own; on a pending amendment a `null` value drops that term from the delta rather than clearing it on the parent. |
| `relation_type` | string (`"amendment"`, `"renewal"`, `"termination"`) | Required on the first link. `amendment` may change `value`, `currency`, `start_date` (effective from, display only), `end_date`, `auto_renew`, `renewal_term_months`, `notice_period_days`, `counterparty_name`, `counterparty_taxpayer_id` and `metadata`; `renewal` only `end_date` and `value`; `termination` only `end_date` (the effective date). |
| `updated_at` | string or null (format: date-time) | Optional precondition: the `updated_at` the client read the contract (or this document's amendment link) with, as the API returned it. If the contract or link changed since, nothing is written and the answer is `409` with `code: ContractChanged`. Not sent, or `null`: the write applies whatever changed meanwhile (last write wins). Compared to the second; a fraction of a second, as a JavaScript date prints it, is read and ignored. New terms and a first link have nothing to have read, so sending one answers `409`; on a pending amendment, send the link's own `updated_at` (the GET on that document). Example: `"2026-10-23T12:00:00Z"`. |

### DocumentEnvelope

Documents sent together to the same signers. Each document keeps its own assignment, status, certificate and downloads.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | Present in single-resource responses. Example: `"envelope"`. |
| `id` * | string |  Example: `"id-example"`. |
| `name` * | string |  Example: `"Contrato de prestação de serviços"`. |
| `team_id` * | string or null | The team of its documents, which share one or none; `null` when everyone in the workspace sees them. Example: `null`. |
| `message` * | string or null |  Example: `"Segue o contrato e seus anexos."`. |
| `documents` * | Array<object { `id*`: string; `position*`: integer (min: 1); `name*`: string; `status*`: string; `artifacts*`: object; additional values: string; `signers*`: Array<object { `id*`: string; `full_name*`: string; `email*`: string or null; `whatsapp_phone_number*`: string or null; `completed*`: boolean; `signed_at*`: string or null (format: date-time) }> }> | The envelope's documents, in the order it lists them. |
| `documents[].id` * | string |  Example: `"id-example"`. |
| `documents[].position` * | integer (min: 1) | The document's place in the envelope's order, from 1. Example: `1`. |
| `documents[].name` * | string |  Example: `"contrato.pdf"`. |
| `documents[].status` * | string | Status code — see GET /v1/documents/statuses. Example: `"pending_signature"`. |
| `documents[].artifacts` * | object; additional values: string | The document's files, as its own read (`GET /v1/documents/{documentId}`) gives them: always `original`, plus `thumbnail` once one exists, and for a certificated document `certificated`, `certificate-page`, `bundle` and, when signed with a digital certificate, `pades`. In the envelope list (`GET /v1/accounts/{accountId}/envelopes`) only `thumbnail`, given without checking that it exists: its URL answers `404` until the thumbnail is generated. Example: `{"original":"https://api.assinafy.com.br/v1/documents/615601fab04c0a3147bb1246/download/original","thumbnail":"https://api.assinafy.com.br/v1/documents/615601fab04c0a3147bb1246/thumbnail"}`. |
| `documents[].signers` * | Array<object { `id*`: string; `full_name*`: string; `email*`: string or null; `whatsapp_phone_number*`: string or null; `completed*`: boolean; `signed_at*`: string or null (format: date-time) }> | The document's signers: a signer appears only on the documents they are on. |
| `documents[].signers[].id` * | string |  Example: `"id-example"`. |
| `documents[].signers[].full_name` * | string |  Example: `"Ana Souza"`. |
| `documents[].signers[].email` * | string or null |  Example: `"ana@example.com"`. |
| `documents[].signers[].whatsapp_phone_number` * | string or null |  Example: `"00000000000"`. |
| `documents[].signers[].completed` * | boolean | Whether they have signed this document. Example: `false`. |
| `documents[].signers[].signed_at` * | string or null (format: date-time) | When they signed this document; `null` until they do. Example: `"2026-11-06T14:30:00Z"`. |
| `counts` * | object or null; additional values: integer | How many of its documents are in each status (status code => count); only the statuses present. An envelope has no status of its own. `null` once it lists no document: every one deleted or taken out. Example: `{"certificated":1,"pending_signature":2}`. |
| `signing_urls` | Array<[`SigningUrl`](#signingurl)> | One entry per signer, as on an assignment (`SigningUrl`): the link of the document their invitation is sent from while it waits for them, else of their first document that still does (the e-mail page asks that document for the invitation again; any of their links opens the whole envelope). Left out for a read-only member. |
| `created_at` * | string (format: date-time) |  Example: `"2026-11-04T12:00:00Z"`. |

### DocumentPage

| Property | Type | Description |
| --- | --- | --- |
| `id` | string |  Example: `"id-example"`. |
| `number` | integer |  Example: `1`. |
| `height` | integer |  Example: `2100`. |
| `width` | integer |  Example: `1275`. |
| `download_url` | string |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/pages/1a/download"`. |

### DocumentRetention

Where a document stands under its workspace's retention period.

| Property | Type | Description |
| --- | --- | --- |
| `deletes_on` * | string or null (format: date) | The day the document is hidden, as its owners were told by e-mail seven days before; it is erased thirty days later. `null` while no hiding is announced for it. Example: `"2027-01-08"`. |
| `kept` * | boolean | An owner chose to keep it: it is never hidden or erased for retention. Example: `false`. |

### DocumentRetentionSetting

How long the workspace keeps its finished documents before hiding and then erasing them, set by its owners.

| Property | Type | Description |
| --- | --- | --- |
| `period` * | string or null (`"P3M"`, `"P6M"`, `"P12M"`, `"P24M"`, `"P60M"`) | An ISO 8601 period in months: 3, 6, 12, 24 or 60 months; anything else answers `400`. `null`, as every workspace starts, keeps them. Example: `"P12M"`. |

### DocumentStatsRow

One period of the document-funnel KPI series. `period` is `YYYY-MM` (monthly) or `YYYY-MM-DD` (daily); series are zero-filled, no gaps. People who only approve a document are not counted as signature requests. Signature requests come with two independent breakdowns: the `signature_requests_notification_*` counters split them by the channels the signer was notified on — a signer reached on more than one channel counts once per channel, so these add up to at least `signature_requests` — while the `signature_requests_verification_*` counters split them by how the signer's identity is verified, and each request has exactly one verification method.

| Property | Type | Description |
| --- | --- | --- |
| `period` | string | `YYYY-MM` (monthly) or `YYYY-MM-DD` (daily). Example: `"2026-06"`. |
| `documents_uploaded` | integer |  Example: `42`. |
| `documents_sent` | integer |  Example: `37`. |
| `signature_requests` | integer |  Example: `61`. |
| `signature_requests_notification_email` | integer | Requests notified by e-mail. Example: `55`. |
| `signature_requests_notification_whatsapp` | integer | Requests notified by WhatsApp. Example: `18`. |
| `signature_requests_verification_email` | integer | Requests verified by an e-mail token. Example: `48`. |
| `signature_requests_verification_whatsapp` | integer | Requests verified by a WhatsApp token. Example: `6`. |
| `signature_requests_verification_digital_certificate` | integer | Requests signed with the signer's own ICP-Brasil digital certificate. Example: `4`. |
| `signature_requests_viewed` | integer | Signature requests whose document was first viewed during the period. Example: `44`. |
| `signature_requests_completed` | integer | Signature requests completed by individual signers during the period. Example: `52`. |
| `documents_certified` | integer |  Example: `30`. |

### DocumentStatus

| Property | Type | Description |
| --- | --- | --- |
| `code` | string |  Example: `"metadata_ready"`. |
| `deletable` | boolean |  Example: `true`. |

### DocumentVerification

The verification result for a document looked up by signature hash. When not verified, `is_valid` is false and the fields about the signing are null.

| Property | Type | Description |
| --- | --- | --- |
| `hash` | string |  Example: `"FE32EDDADE7CBDDCBB934E7402047450B0E59C02"`. |
| `id` | string or null |  Example: `"id-example"`. |
| `agreement_code` | string or null | Agreement code printed on the document certificate. Example: `"550E8400-E29B-41D4-A716-446655440000"`. |
| `status` | string or null |  Example: `"certificated"`. |
| `page_count` | string or null |  Example: `"1"`. |
| `signer_count` | string or null | `null` too on a document sent with `hide_signer_count`. Example: `"1"`. |
| `completed_count` | integer or null | As `signer_count`. Example: `1`. |
| `completed_at` | string or null (format: date-time) | When the last signature was made. Example: `"2023-01-27T19:27:44Z"`. |
| `certificated_at` | string or null (format: date-time) | When certification was first recorded by the document_ready event. Null when no certification event is available, including some historical documents. Example: `"2023-01-27T19:27:45Z"`. |
| `verified_at` | string (format: date-time) | When this check ran (the time of the request). It says nothing about when the document was signed or certified. Example: `"2023-01-27T19:27:46Z"`. |
| `is_valid` | boolean |  Example: `true`. |
| `message` | string | Reason when not valid; for a document its workspace's retention erased, that it is authentic, when it was signed and when it was erased. Example: `""`. |
| `erased_at` | string or null (format: date-time) | When the workspace's retention period erased the document: its files, names and signers are gone, and only its hashes and dates remain. `null` otherwise. Example: `null`. |

### EmbedOrigin

An origin allowed to embed the workspace's signing pages.

| Property | Type | Description |
| --- | --- | --- |
| `id` | string | Embed origin ID. Example: `"6f1c2a9e0b"`. |
| `resource` | string | Only when one is created or updated. Example: `"account_embed_origin"`. |
| `origin` | string | Exact `scheme://host[:port]`. Example: `"https://app.example.com"`. |
| `created_at` | string (format: date-time) |  Example: `"2026-11-04T12:05:00Z"`. |

### EmbedSession

A single-use embed session for an embedded signer.

| Property | Type | Description |
| --- | --- | --- |
| `url` | string | Load this URL in an iframe within 5 minutes. Opening it spends the token. Example: `"https://app.assinafy.com.br/embed/3f2c9a1e5b7d4c68a0e1f2b3c4d5e6f708192a3b4c5d6e7f8091a2b3c4d5e6f7"`. |
| `expires_at` | string (format: date-time) |  Example: `"2026-11-04T12:05:00Z"`. |

### EmbedSessionExchange

What the embed page gets for a session token.

| Property | Type | Description |
| --- | --- | --- |
| `signer_access_code` | string | The signer's access code, used by the embed page only. |
| `signer_id` | string |  Example: `"signer-id-example"`. |
| `document_id` | string |  Example: `"document-id-example"`. |
| `verification_method` | string |  Example: `"Email"`. |
| `embed_origins` | Array<string> |  Example: `["https://app.example.com"]`. |

### Envelope

Standard success wrapper. Operations add their own `data`.

| Property | Type | Description |
| --- | --- | --- |
| `status` | integer | HTTP status code, mirrored in the body. Example: `200`. |
| `message` | string | Human-readable message; empty on success. Example: `""`. |

### EnvelopeActivity

A document activity of an envelope's trail, naming its document.

| Property | Type | Description |
| --- | --- | --- |
| `id` | integer |  Example: `4`. |
| `event` | string | Event type code. Example: `"assignment_created"`. |
| `message` | string |  Example: `"Assignment created by John Smith."`. |
| `payload` | object or Array<any> or null; additional values: any (max items: 0) | `[]` for the events that record nothing (`document_uploaded`, `document_metadata_ready`, `document_prepared`). Otherwise an event-specific snapshot taken when the event happened, with the same keys as the webhook of that event (see **Webhook Payloads**). The common ones: `user_name` (`assignment_created`, `user_rejected_document`); `signer_full_name` (every `signer_*` and `signature_*` event); `signer_email`, `signer_whatsapp_phone_number` and `notification_method` (the `signature_*` events); `reviewer_name` (identity review decisions); `error_message` (`document_processing_failed`). `message` already carries the actor's name, translated, so clients can show it as is. A `*_at` key inside the payload is returned as an ISO 8601 string here, as in every API response, but as a Unix integer in webhook bodies. |
| `origin` | object or null { `ip`: string or null; `location`: object { `city`: string; `region`: string; `region_code`: string; `postal_code`: string; `country`: string; `continent`: string; `latitude`: string; `longitude`: string; `timezone`: string; `metro_code`: string }; `user-agent`: string } | Request origin when available. |
| `origin.ip` | string or null | `null` when the request carried no client address. Example: `"172.19.0.1"`. |
| `origin.location` | object { `city`: string; `region`: string; `region_code`: string; `postal_code`: string; `country`: string; `continent`: string; `latitude`: string; `longitude`: string; `timezone`: string; `metro_code`: string } | Where the address is, when known: any of the keys below. |
| `origin.location.city` | string |  Example: `"Florianópolis"`. |
| `origin.location.region` | string |  Example: `"Santa Catarina"`. |
| `origin.location.region_code` | string |  Example: `"SC"`. |
| `origin.location.postal_code` | string |  Example: `"88000-000"`. |
| `origin.location.country` | string |  Example: `"BR"`. |
| `origin.location.continent` | string |  Example: `"SA"`. |
| `origin.location.latitude` | string |  Example: `"-27.59"`. |
| `origin.location.longitude` | string |  Example: `"-48.54"`. |
| `origin.location.timezone` | string |  Example: `"America/Sao_Paulo"`. |
| `origin.location.metro_code` | string |  Example: `"807"`. |
| `origin.user-agent` | string |  |
| `created_at` | string (format: date-time) |  Example: `"2022-07-19T19:28:13Z"`. |
| `document_id` * | string | The document the activity is about. Example: `"document-id-example"`. |
| `document_name` * | string |  Example: `"Contrato.pdf"`. |

### EnvelopeCreateRequest

An envelope as sent: on creation, and to estimate what creating it would cost.

| Property | Type | Description |
| --- | --- | --- |
| `name` * | string (min length: 1) (max length: 255) | What the invitation calls what is being signed, in place of a document's name. `<` is refused (`400`). Example: `"Contrato de prestação de serviços"`. |
| `message` | string or null | Optional message sent to every signer; their invitation adds the names of the documents they are on. Example: `"Segue o contrato e seus anexos."`. |
| `max_total_credits` | number or null (min: 0) | Optional ceiling on what this request may spend (`null` or left out, none), as on an assignment: refused with `409` and code `CreditCeilingExceeded`, nothing created or charged, when the envelope's total credits are above it. A value that is not a number of credits, zero or more, answers `400`; numeric text counts, as a form-encoded body sends it. The estimate ignores it. Example: `1.5`. |
| `allow_handoff` | boolean or null | Paid plans only. A verified Email or Whatsapp signer can transfer all remaining eligible documents in the envelope, each document once. One invitation is charged, by the original channel, at the price in effect then. |
| `reminder` | string or null (`"daily"`, `"weekly"`) | Automatic e-mail reminders, as on an assignment, for the whole envelope: each signer gets one for all their documents of it still to sign, from their invitation, and stopping them stops the envelope's. A document added later takes the envelope's. Left out or `null`, none; anything else answers `400`, and any on the free plan `403` (`PlanRestricted`). The estimate checks it and prices nothing for it. Example: `"weekly"`. |
| `require_signature_image` | boolean or null | `true`: a signer signs only once they have a signature image, as in **Create assignment**, for every document of the envelope; one added later takes the envelope's. A `DigitalCertificate` signer needs none. `false`, `null` or left out, signing as before; anything else answers `400`. Example: `false`. |
| `hide_signers` | boolean or null | Paid plans only (`403`, `PlanRestricted`). `true`: the signers are hidden from each other, as in **Create assignment**, on every document of the envelope; one added later takes the envelope's. Not with a `DigitalCertificate` signer (`400`). `false`, `null` or left out, as before; anything else answers `400`. Example: `false`. |
| `hide_signer_count` | boolean or null | Only with `hide_signers: true` (`400` otherwise): the signers are not told how many they are, as in **Create assignment**; a document added later takes the envelope's. Example: `false`. |
| `signers` * | Array<object { `id*`: string (min length: 1); `verification_method`: string (`"Email"`, `"Whatsapp"`, `"DigitalCertificate"`, `"IdDocumentFaceMatchBasic"`); `notification_methods`: Array<string (`"Email"`, `"Whatsapp"`)> (max items: 1); `embedded`: boolean; `sign_as`: string or null (`"Sign"`, `"Approve"`, `"Acknowledge"`, `"Party"`, `"Witness"`, `"Intervening"`, `"Receipt"`, `"IssuerEndorserGuarantor"`, `"IssuerEndorserGuarantorSurety"`, `"Surety"`, `"PartySurety"`, `"JointDebtor"`, `"PartyJointDebtor"`, `"ContractingParty"`, `"ContractedParty"`, `"Landlord"`, `"Tenant"`, `"Buyer"`, `"Seller"`, `"AttorneyInFact"`, `"LegalRepresentative"`, `"Employer"`, `"Employee"`) }> (min items: 1) (max items: 20) | Every signer of the envelope, once, by id: up to 20. They all sign at once: an envelope takes no `step`. |
| `signers[].id` * | string (min length: 1) | An existing signer's ID. Example: `"id-example"`. |
| `signers[].verification_method` | string (`"Email"`, `"Whatsapp"`, `"DigitalCertificate"`, `"IdDocumentFaceMatchBasic"`) | As on an assignment. A `DigitalCertificate` signer signs only virtual documents, alone on each, each with their certificate, and is charged on each. An `IdDocumentFaceMatchBasic` signer checks their identity once for the whole envelope, and is charged for it once. Example: `"Email"`. |
| `signers[].notification_methods` | Array<string (`"Email"`, `"Whatsapp"`)> (max items: 1) | As on an assignment: one method, inferred from `verification_method` when left out. Example: `["Email"]`. |
| `signers[].embedded` | boolean | As on an assignment: the signer signs inside your app, through an embed session, on every document of the envelope, the ones added later too. Their `signing_urls` entry has no link (`url` is `null`). An embed session minted on any of their documents still waiting for them lists the documents of the envelope they still have to sign, and the code their invitation carries verifies them there. |
| `signers[].sign_as` | string or null (`"Sign"`, `"Approve"`, `"Acknowledge"`, `"Party"`, `"Witness"`, `"Intervening"`, `"Receipt"`, `"IssuerEndorserGuarantor"`, `"IssuerEndorserGuarantorSurety"`, `"Surety"`, `"PartySurety"`, `"JointDebtor"`, `"PartyJointDebtor"`, `"ContractingParty"`, `"ContractedParty"`, `"Landlord"`, `"Tenant"`, `"Buyer"`, `"Seller"`, `"AttorneyInFact"`, `"LegalRepresentative"`, `"Employer"`, `"Employee"`) | As on an assignment: the capacity the signer signs in, here on every document of the envelope they are on, the ones added later too. `Sign`, plain signing, when left out or `null`; any other value prints on their row of each document's certificate page and is read back per document with **Get signer capacities**. Matched exactly; anything else answers `400` naming `signers[i].sign_as`. The estimate checks it and prices nothing for it. Example: `"Witness"`. |
| `documents` * | Array<[`EnvelopeDocumentRequest`](#envelopedocumentrequest)> (min items: 1) (max items: 20) | The documents, in the order the envelope lists them: up to 20. |

### EnvelopeDocumentRequest

A document of an envelope, as sent on creation (`documents[]`) and when added.

| Property | Type | Description |
| --- | --- | --- |
| `id` * | string (min length: 1) | A `metadata_ready` document of the workspace with no assignment, filed under the same team as the envelope's other documents, or under none as they are (`400` otherwise). Example: `"id-example"`. |
| `method` | string (`"virtual"`, `"collect"`) | As on an assignment: `virtual` (the default), signed on its virtual page, or `collect`, signed on the fields placed in `entries`. |
| `entries` | Array<object { `page_id*`: string; `fields*`: Array<object { `signer_id*`: string; `field_id*`: string; `display_settings*`: [`DisplaySettings`](#displaysettings); `field_name`: string or null (max length: 255); `field_required`: boolean or null }> }> (min items: 1) | Required for `collect`, as on an assignment: the fields placed on each page of the document. Its signers are the ones on its fields, exactly its `signer_ids`. |
| `entries[].page_id` * | string | A page of the document. |
| `entries[].fields` * | Array<object { `signer_id*`: string; `field_id*`: string; `display_settings*`: [`DisplaySettings`](#displaysettings); `field_name`: string or null (max length: 255); `field_required`: boolean or null }> | The fields placed on this page. A page with none adds nothing, as on an assignment. |
| `entries[].fields[].signer_id` * | string | A signer of the document. |
| `entries[].fields[].field_id` * | string | A field definition of the workspace. |
| `entries[].fields[].display_settings` * | [`DisplaySettings`](#displaysettings) |  |
| `entries[].fields[].field_name` | string or null (max length: 255) | The field's name on this document, shown to the signer in place of its definition's, which stays as it is. Its definition's when left out, `null` or blank. Not text, longer than 255 characters (an emoji counts as about 13) or with HTML, `400`. Not used for a `signature`, `initial` or `signatureDate` field. Example: `"Cargo na empresa"`. |
| `entries[].fields[].field_required` | boolean or null | Whether this document needs the field's value, in place of its definition's `is_required`, which stays as it is: `false`, the signer may leave it empty; `true`, they must fill it. Its definition's when left out or `null`; anything else, `400`. Not used for a `signature`, `initial` or `signatureDate` field, always required. Example: `false`. |
| `signer_ids` * | Array<string> (min items: 1) | The signers of this document, each listed once: on creation, signers listed in `signers`; when added, signers of the envelope's documents. Example: `["fa8c140cb49b79f940aab95fddd"]`. |
| `expires_at` | string or number or null | This document's expiration, read as on an assignment, at least one hour in the future. Text is read as a date: ISO 8601 is the format to send (a UTC offset in the value is honored, a value without one is read as UTC, and a date alone means 23:59 UTC that day), and text that is a number is Unix time. A number is Unix time in seconds, its fraction dropped. Null, 0, an empty text or leaving it out means no expiration; a value that can't be read as a date answers `400`. Example: `"2026-12-31T23:59:59Z"`. |
| `copy_receiver_ids` | Array<string> | Signer IDs that only receive a copy of this document, as on an assignment. Example: `["cr8c140cb49b79f940aab95fddd"]`. |

### ErrorEnvelope

Standard error wrapper. `status` mirrors the HTTP status code.

| Property | Type | Description |
| --- | --- | --- |
| `status` | integer |  Example: `400`. |
| `message` | string | Human-readable error message. Example: `"Bad request."`. |
| `data` | object or null | Always `null`. Example: `null`. |
| `code` | string | On the refusals a client can act on: see Reading a refusal, and the route's own description. Example: `"PlanRestricted"`. |
| `errors` | Array<object { `field*`: string or null; `code*`: string; `message*`: string }> | On a `400` about a field (a model's validation, a missing or an unknown field): one entry per field in error, or one with `field` `null` about the request as a whole; `message` stays the first entry's. See Reading a refusal. |
| `errors[].field` * | string or null | The field as sent, a dot for a nested one (`address.line1`) and brackets for an item of a list (`user_ids[0]`); `null` when the request as a whole is refused. Example: `"full_name"`. |
| `errors[].code` * | string | `Required`, `UnknownField` or `Invalid`; the contract endpoints have codes of their own. Example: `"Required"`. |
| `errors[].message` * | string | In the platform's language. Example: `"Full Name cannot be blank."`. |

### Feature

An add-on feature enabled by a plan or subscription.

| Property | Type | Description |
| --- | --- | --- |
| `id` | string |  Example: `"id-example"`. |
| `code` | string | Internal feature code. Example: `"WhatsappNotification"`. |
| `name` | string | Human-readable feature name. Example: `"WhatsApp Notification"`. |

### Field

A reusable field definition.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | Always `field_definition` in single-resource responses; list items carry none. Example: `"field_definition"`. |
| `id` | string |  Example: `"id-example"`. |
| `name` | string |  Example: `"Signature"`. |
| `type` | string | One of the types `GET /v1/field-types` lists, or a built-in one. A `checkbox` takes `true` (ticked) or `false`; a `choice` takes one of its `choices`, exactly. A required `checkbox` must be `true`. Example: `"signature"`. |
| `choices` | Array<string> | A pick-one field's options (type `choice`): 2 to 20 different plain texts of up to 100 characters: no line break or other control character, `<`, `>` or HTML entity (`&amp;`), no space at either end, and only characters Windows-1252 has (the certificate prints them in it). Only a `choice` definition has them. On an assignment's item, the choices offered when the assignment was created: editing the definition changes them for later assignments only. Example: `["Mensal","Anual"]`. |
| `display` | string (`"menu"`, `"radio"`) | How a pick-one (type `choice`) is shown on the signing page: `menu`, a dropdown, or `radio`, one button per choice. Only a `choice` definition has it; on an assignment's item it is the definition's as it is now. The certificate prints the chosen text either way. Example: `"menu"`. |
| `regex` | string or null |  |
| `is_pre_defined` | boolean |  |
| `is_active` | boolean | Whether the field is offered for new placements: the field list leaves an inactive one out unless `include_inactive` is set. Documents and templates already using an inactive field keep working: its values are still validated and signed. |
| `is_required` | boolean |  |
| `is_standard` | boolean |  |
| `is_read_only` | boolean |  |
| `is_visible` | boolean |  |

### FieldType

A supported field/validation type.

| Property | Type | Description |
| --- | --- | --- |
| `type` | string |  Example: `"cpf"`. |
| `name` | string |  Example: `"CPF"`. |

### FieldValidation

The result of validating a value against a field definition.

| Property | Type | Description |
| --- | --- | --- |
| `type` | string | The field's validation type. Example: `"cpf"`. |
| `success` | boolean |  Example: `true`. |
| `error_message` | string | Empty when valid. Example: `""`. |

### FieldValidationResult

A per-field result from a multi-field validation.

| Property | Type | Description |
| --- | --- | --- |
| `field_id` | string |  Example: `"field-id-example"`. |
| `type` | string |  Example: `"cpf"`. |
| `success` | boolean |  Example: `false`. |
| `error_message` | string |  Example: `"Invalid CPF."`. |

### FieldValue

What a signer gives a field.

One of: string, number, boolean, `null`, an array of [`FieldValue`](#fieldvalue), or an object whose values are
[`FieldValue`](#fieldvalue).

### HiddenDocument

A document the workspace's retention period hid and has not erased yet.

| Property | Type | Description |
| --- | --- | --- |
| `id` * | string |  Example: `"id-example"`. |
| `name` * | string or null | Its name; `null` only for a document stored without one. Example: `"Contrato.pdf"`. |
| `hidden_on` * | string (format: date) | The day it was hidden. Example: `"2027-01-08"`. |
| `erases_on` * | string (format: date) | The day it is erased, thirty days later, while the workspace is on a plan with its own retention period (off it, the erasure waits for the plan); an owner can restore it until then. Example: `"2027-02-07"`. |

### MfaChallenge

The user has two-factor authentication on: no access token yet. The login completes with `mfa_token` and a code from a second factor.

| Property | Type | Description |
| --- | --- | --- |
| `mfa_required` * | boolean | Always `true`. |
| `mfa_token` * | string | Single-use; expires 5 minutes after the login. |
| `methods` * | Array<string> | The second factors the user set up: `Totp`, an authenticator app. |

### NotificationHistoryEntry

A single notification delivery record for a signer channel.

| Property | Type | Description |
| --- | --- | --- |
| `event` | string |  Example: `"signature_request"`. |
| `status` | string (`"sent"`, `"delivered"`, `"opened"`, `"failed"`) | Furthest delivery stage reached. `opened` means the email was opened/clicked or the WhatsApp message was read. Example: `"failed"`. |
| `error_code` | string or null (`"MailboxFull"`, `"AddressNotFound"`, `"AddressSuppressed"`, `"ContentRejected"`, `"MarkedAsSpam"`, `"NotOnWhatsapp"`, `"RecipientRestricted"`, `"NotSent"`, `"Unknown"`) | Why the notification failed. Only set when `status` is `failed`. Example: `"MailboxFull"`. |
| `error_message` | string or null | Human-readable, localized explanation of `error_code`. Only set when `status` is `failed`. Example: `"A caixa de entrada do destinatário está cheia. Peça ao signatário para liberar espaço ou use outro e-mail."`. |
| `sent_at` | string or null (format: date-time) |  Example: `"2026-07-07T12:00:00Z"`. |
| `failed_at` | string or null (format: date-time) |  Example: `"2026-07-07T12:05:00Z"`. |

### NotificationPolicy

The workspace's notification rules, set by its owners.

| Property | Type | Description |
| --- | --- | --- |
| `editable` | boolean | Whether the requesting user is an owner and can change the policy. Example: `true`. |
| `owners_receive_all` | boolean | Owners also get the push alerts for every member's documents. Each owner's own preferences still apply. Example: `false`. |
| `events` | [`NotificationPolicyEvents`](#notificationpolicyevents) |  |

### NotificationPolicyEvents

Every e-mail and push alert, keyed by notification type, but the plan's usage notices (`PlanLimitNear`, `PlanLimitReached`), which each owner switches for themselves (Get my notification preferences). `false` means the workspace never sends it. New keys may be added.

| Property | Type | Description |
| --- | --- | --- |
| `DocumentCompleted` | boolean |  Example: `true`. |
| `SignerDeclined` | boolean |  Example: `true`. |
| `DocumentCancelled` | boolean |  Example: `true`. |
| `DocumentAboutToExpire` | boolean |  Example: `true`. |
| `DocumentExpired` | boolean |  Example: `true`. |
| `DocumentExpirationReset` | boolean |  Example: `true`. |
| `DocumentProcessingFailed` | boolean |  Example: `true`. |
| `TemplateProcessingFailed` | boolean |  Example: `true`. |
| `SignerWhatsappFailed` | boolean |  Example: `true`. |
| `SignerEmailFailed` | boolean |  Example: `true`. |
| `ContractRenewalNotice` | boolean |  Example: `true`. |
| `ContractExpiring` | boolean |  Example: `true`. |
| `ContractExpired` | boolean |  Example: `true`. |
| `ContractRenewed` | boolean |  Example: `true`. |
| `SignerViewed` | boolean |  Example: `false`. |
| `SignerSigned` | boolean |  Example: `true`. |
| `SignerIdentityReviewRequired` | boolean | Turns off the push only; the identity review e-mail is always sent. Example: `true`. |

### NotificationPreferences

Owner-facing e-mails, keyed by notification type: about documents, and about the plan of the workspaces the user owns. `true` means the e-mail is sent.

| Property | Type | Description |
| --- | --- | --- |
| `DocumentCompleted` | boolean | Every signer has signed and the document is certified. Example: `true`. |
| `SignerDeclined` | boolean | A signer declined to sign. Example: `true`. |
| `DocumentCancelled` | boolean | The document was cancelled. Example: `true`. |
| `DocumentAboutToExpire` | boolean | The signature deadline is approaching. Example: `true`. |
| `DocumentExpired` | boolean | The signature deadline passed. Example: `true`. |
| `DocumentExpirationReset` | boolean | The signature deadline was extended. Example: `true`. |
| `DocumentProcessingFailed` | boolean | An uploaded document could not be processed. Example: `true`. |
| `TemplateProcessingFailed` | boolean | A template could not be processed. Example: `true`. |
| `SignerWhatsappFailed` | boolean | A WhatsApp notification to a signer could not be delivered. Example: `true`. |
| `SignerEmailFailed` | boolean | A signature request e-mail could not be delivered. Example: `true`. |
| `ContractRenewalNotice` | boolean | A tracked contract entered its notice period: it is about to end or to renew. Example: `true`. |
| `ContractExpiring` | boolean | A tracked contract ends in 45 or in 30 days. Example: `true`. |
| `ContractExpired` | boolean | A tracked contract ended without renewal. Example: `true`. |
| `ContractRenewed` | boolean | A tracked contract was auto-renewed into its next term. Example: `true`. |
| `PlanLimitNear` | boolean | A Free workspace the user owns used most of its month's documents. Sent once a month, by its sends, to each of its owners. Example: `true`. |
| `PlanLimitReached` | boolean | A Free workspace the user owns spent its month's last document. Sent once a month, by its sends, to each of its owners. Example: `true`. |

### OAuthRevokeRequest

Body of `POST /v1/oauth/revoke`. Sent form-encoded per RFC 7009, or as JSON.

| Property | Type | Description |
| --- | --- | --- |
| `token` * | string |  |
| `token_type_hint` | string (`"access_token"`, `"refresh_token"`) |  |
| `client_id` * | string |  |
| `client_secret` | string |  |

### OAuthTokenRequest

Body of `POST /v1/oauth/token`. Sent form-encoded per RFC 6749, or as JSON.

| Property | Type | Description |
| --- | --- | --- |
| `grant_type` * | string (`"authorization_code"`, `"refresh_token"`, `"urn:ietf:params:oauth:grant-type:token-exchange"`) | `urn:ietf:params:oauth:grant-type:token-exchange` is for internal service clients only (Assinafy's own MCP server) — an ordinary confidential or public client authenticates with it and always gets `invalid_client`, exactly as an unrecognized client would. Everyday integrators use `authorization_code` and `refresh_token`. |
| `code` | string | Required for `authorization_code`. |
| `redirect_uri` | string (format: uri) | Required for `authorization_code`. |
| `code_verifier` | string | Required for `authorization_code`. RFC 7636: 43-128 characters from [A-Za-z0-9-._~]. Shorter values are rejected with `invalid_grant`. |
| `refresh_token` | string | Required for `refresh_token`. |
| `client_id` * | string |  |
| `client_secret` | string | Confidential clients only. Public clients authenticate with PKCE and are never issued a secret; the token-exchange grant requires a confidential, internal-service client and therefore always requires this. |
| `resource` | string (format: uri) | RFC 8707 resource indicator. For `authorization_code`/`refresh_token`, optional; when present it must be the `resource` value published by /.well-known/oauth-protected-resource and must match the one sent to /authorize, otherwise `invalid_target`. For the token-exchange grant it is REQUIRED and must equal this API's own resource identifier exactly (never a front-end resource such as the MCP server), otherwise `invalid_target`. |
| `subject_token` | string | Token-exchange grant only. Required. The front-end resource's access token being traded in. Must be a live, original (never itself exchanged) token minted for a resource this server issues tokens for, other than this API's own audience. |
| `subject_token_type` | string (`"urn:ietf:params:oauth:token-type:access_token"`) | Token-exchange grant only. Required; only `urn:ietf:params:oauth:token-type:access_token` is supported. |
| `requested_token_type` | string (`"urn:ietf:params:oauth:token-type:access_token"`) | Token-exchange grant only. Optional; when present it must agree with the only type this server issues. |

### PublicDocument

What anyone with the document's ID sees of it.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string |  Example: `"document"`. |
| `id` | string |  Example: `"id-example"`. |
| `name` | string |  Example: `"Contract.pdf"`. |
| `page_count` | string | Number of pages, as text. Example: `"3"`. |
| `created_by` | string | Name of who sent it, or of the workspace. Example: `"Jane Doe"`. |

### PushPreferences

Document alerts sent as push notifications to the user's phones, keyed by notification type. `true` means the push is sent. Separate from the e-mail preferences. New keys may be added.

| Property | Type | Description |
| --- | --- | --- |
| `SignerViewed` | boolean | A signer opened the document for the first time. Example: `true`. |
| `SignerSigned` | boolean | A signer signed the document. Example: `true`. |
| `DocumentCompleted` | boolean | Every signer has signed and the document is certified. Example: `true`. |
| `SignerDeclined` | boolean | A signer declined to sign. Example: `true`. |
| `DocumentAboutToExpire` | boolean | The signature deadline is approaching. Example: `true`. |
| `DocumentExpired` | boolean | The signature deadline passed. Example: `true`. |
| `SignerIdentityReviewRequired` | boolean | A signer's identity awaits the sender's review. The e-mail for this is always sent. Example: `true`. |
| `SignerWhatsappFailed` | boolean | A WhatsApp notification to a signer could not be delivered. Example: `true`. |

### ResendCostEstimate

Credits a reminder to one signer will take, and whether the account can pay for it. A reminder uses no document.

| Property | Type | Description |
| --- | --- | --- |
| `total` | number | Sum of the `breakdown` costs. Example: `0.45`. |
| `breakdown` | Array<object { `code`: string; `name`: string; `cost`: number }> |  |
| `breakdown[].code` | string |  Example: `"NotificationWhatsappResend"`. |
| `breakdown[].name` | string |  Example: `"Whatsapp Notification Resend"`. |
| `breakdown[].cost` | number |  Example: `0.45`. |
| `credit_balance` | number or null | Credits available. `null` when the account's credits are not limited. Example: `10`. |
| `has_sufficient_credits` | boolean | Whether the reminder would pass its credit check now: the check the reminder itself makes, so a contract that allows overage passes with a low `credit_balance`, and a plan whose payment is pending doesn't, whatever the balance. Example: `true`. |

### ScheduledSend

A **Create assignment** or **Create envelope** request kept until `send_at`, then made as that route makes it, by the member who scheduled it.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string |  Example: `"scheduled_send"`. |
| `id` * | string |  Example: `"id-example"`. |
| `type` * | string (`"assignment"`, `"envelope"`) | What it creates. Example: `"assignment"`. |
| `document_ids` * | Array<string> | The documents it sends: one for an assignment, the envelope's for an envelope. A deleted document is left out. Example: `["615601fab04c0a3147bb1246"]`. |
| `status` * | string (`"pending"`, `"processing"`, `"sent"`, `"cancelled"`, `"failed"`) | `pending` until `send_at` (or **Send a scheduled send now**); `processing` while its request is being made; then `sent` (the request was made; its invitations go out right after), `failed` or, if cancelled while pending, `cancelled`. A send whose run was interrupted while `processing` made nothing, and fails within about an hour. Example: `"pending"`. |
| `send_at` * | string (format: date-time) | When it was scheduled to go. It stays as scheduled when the send is postponed (`next_attempt_at`). Example: `"2026-11-20T12:00:00Z"`. |
| `next_attempt_at` * | string or null (format: date-time) | Set while a `pending` send is postponed by the free plan's daily signer email limit: when it is tried again, as the limit has room for its invitations then. `null` for a send that was never held back; once the send is over it keeps its last value. Example: `null`. |
| `assignment_id` * | string or null | The assignment it created, once an `assignment` is `sent`. Example: `null`. |
| `envelope_id` * | string or null | The envelope it created, once an `envelope` is `sent`; `null` again once the envelope is deleted. Example: `null`. |
| `failure_reason` * | string or null | Why it was not sent, once `failed`: the refusal the create route answered then (no documents or credits left, a signer removed, the document already sent, the plan without Envelopes), that the workspace is being deleted, that the member who scheduled it left the workspace, or that the free plan's daily signer email limit held it back for 7 days after `send_at`. Written in Portuguese. Example: `null`. |
| `created_at` * | string (format: date-time) |  Example: `"2026-11-14T18:00:00Z"`. |
| `processed_at` * | string or null (format: date-time) | When it was sent, failed or cancelled. Example: `null`. |

### SendConflict

What the error of a send refused with `409` adds, when it takes `max_total_credits` and an `Idempotency-Key`.

| Property | Type | Description |
| --- | --- | --- |
| `status` | integer |  Example: `409`. |
| `code` | string (`"CreditCeilingExceeded"`, `"IdempotencyKeyInUse"`) |  |
| `total_credits` | number | With `CreditCeilingExceeded`: what the send costs now. Example: `1.5`. |
| `max_total_credits` | number | With `CreditCeilingExceeded`: the ceiling it was sent with. Example: `1`. |

### Signer

A signing party belonging to a workspace account.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | Present in single-resource responses. Example: `"signer"`. |
| `id` | string |  Example: `"id-example"`. |
| `full_name` | string |  Example: `"John Signer"`. |
| `email` | string or null (format: email) |  Example: `"contact@example.com"`. |
| `whatsapp_phone_number` | string or null | E.164 format; normalized on save. A number written with `+` is read with the country code it names first, and as Brazilian if it isn't valid there; one without `+` is read as a Brazilian area code and number first. Example: `"00000000000"`. |
| `government_id` | string or null | Signer's normalized CPF (11 digits) or CNPJ (14 characters; may be alphanumeric). Example: `"00000000000"`. |
| `has_accepted_terms` | boolean |  Example: `false`. |
| `language` | string or null (`"pt-BR"`, `"en"`) | The language the signer chose on the signing page, kept for their later signature requests in the workspace and for the e-mails sent to them. `null` until they choose one: their e-mails are then in Brazilian Portuguese. Example: `null`. |

### SignerIdentityReview

| Property | Type | Description |
| --- | --- | --- |
| `id` | string |  Example: `"id-example"`. |
| `status` | string (`"Pending"`, `"InReview"`, `"Approved"`, `"Declined"`, `"Expired"`, `"Abandoned"`) |  Example: `"InReview"`. |
| `verification_method` | string (`"IdDocumentFaceMatchBasic"`) |  Example: `"IdDocumentFaceMatchBasic"`. |
| `reason_codes` | Array<object { `code`: string; `description`: string }> | Why the provider sent it to review, in its order. Unknown codes have the code as description. |
| `reason_codes[].code` | string |  Example: `"NAME_MISMATCH"`. |
| `reason_codes[].description` | string |  Example: `"Nome no documento difere do cadastrado (similaridade 52%)"`. |
| `evidence_available` | boolean |  Example: `true`. |
| `expected` | object or null { `name`: string or null; `cpf`: string or null } | What the signer was registered with. |
| `expected.name` | string or null |  Example: `"Maria da Silva"`. |
| `expected.cpf` | string or null |  Example: `"52998224725"`. |
| `document` | object or null { `type`: string or null; `name`: string or null; `cpf`: string or null } | What was read from the document. |
| `document.type` | string or null |  Example: `"CNH"`. |
| `document.name` | string or null |  Example: `"MARIA SILVA"`. |
| `document.cpf` | string or null |  Example: `"52998224725"`. |
| `matches` | object or null { `cpf`: boolean or null; `name`: number or null; `birth_date`: boolean or null } |  |
| `matches.cpf` | boolean or null |  Example: `true`. |
| `matches.name` | number or null | Name similarity, 0-1. Example: `0.5217`. |
| `matches.birth_date` | boolean or null |  Example: `null`. |
| `checks` | Array<object { `name`: string; `result`: string; `score`: number or null; `reasons`: Array<string> }> |  |
| `checks[].name` | string |  Example: `"name"`. |
| `checks[].result` | string | pass, review, skipped, or a failure result. Example: `"review"`. |
| `checks[].score` | number or null |  Example: `0.5217`. |
| `checks[].reasons` | Array<string> |  Example: `["NAME_MISMATCH"]`. |
| `images` | Array<string (`"document_front"`, `"document_back"`, `"document_pdf"`, `"face"`)> | The evidence images the reviewer can open with **Signer identity review image**, in display order: `document_front`, `document_back`, `document_pdf`, `face`. Only while `status` is `InReview`; empty once decided. Example: `["document_front","document_back","face"]`. |
| `ruleset_version` | string or null |  Example: `"2026-10-12.2"`. |
| `evidence_sha256` | string or null |  Example: `"evidence-sha256-example"`. |
| `reviewed_by` | object or null { `id`: string; `name`: string } |  |
| `reviewed_by.id` | string |  Example: `"Kx9pQ2"`. |
| `reviewed_by.name` | string |  Example: `"Ana Souza"`. |
| `reviewed_at` | string or null (format: date-time) |  Example: `"2026-10-13T21:05:00Z"`. |
| `review_note` | string or null |  Example: `"Conferido por videochamada."`. |
| `completed_at` | string or null (format: date-time) |  Example: `"2026-10-13T21:05:00Z"`. |

### SignerReplacementPreview

What passes to a new person when a signer hands off or is replaced.

| Property | Type | Description |
| --- | --- | --- |
| `documents` * | Array<object { `id`: string; `name`: string }> | The pending documents that change hands together, all of the signer's in an envelope. Send their ids back in this order. |
| `documents[].id` | string |  Example: `"id-example"`. |
| `documents[].name` | string |  Example: `"document.pdf"`. |
| `channels` * | Array<string (`"Email"`, `"Whatsapp"`)> | How the new person is invited and verified, as the signer was: they need contact details for each. Example: `["Email"]`. |
| `credits` * | number | What the new invitation costs the workspace; `0` when it is free or the signer's step has not started yet, and always `0` in the signer's own read. Example: `0`. |

### SignerSelf

The current signer, as returned by `GET /v1/signers/self`. Extends Signer with the signature-state flags that are only computed for the authenticated signer.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | Present in single-resource responses. Example: `"signer"`. |
| `id` | string |  Example: `"id-example"`. |
| `full_name` | string |  Example: `"John Signer"`. |
| `email` | string or null (format: email) |  Example: `"contact@example.com"`. |
| `whatsapp_phone_number` | string or null | E.164 format; normalized on save. A number written with `+` is read with the country code it names first, and as Brazilian if it isn't valid there; one without `+` is read as a Brazilian area code and number first. Example: `"00000000000"`. |
| `government_id` | string or null | Signer's normalized CPF (11 digits) or CNPJ (14 characters; may be alphanumeric). Example: `"00000000000"`. |
| `has_accepted_terms` | boolean |  Example: `false`. |
| `language` | string or null (`"pt-BR"`, `"en"`) | The language the signer chose on the signing page, kept for their later signature requests in the workspace and for the e-mails sent to them. `null` until they choose one: their e-mails are then in Brazilian Portuguese. Example: `null`. |
| `has_signature` | boolean | Whether the signer has a saved signature image stored. Example: `true`. |
| `has_initial` | boolean | Whether the signer has a saved initials image stored. Example: `false`. |
| `is_signature_reusable` | boolean | Whether the signer opted to reuse their saved signature/initials in future processes. When false, clients should not pre-render the saved image even if `has_signature`/`has_initial` is true. Example: `false`. |
| `verification_method` | string (`"Email"`, `"Whatsapp"`, `"DigitalCertificate"`, `"IdDocumentFaceMatchBasic"`) | How this signature request verifies the signer. `Email`/`Whatsapp` ask for the 6-digit code; `IdDocumentFaceMatchBasic` runs the identity document check instead (see **Identity document verification status**). Example: `"Email"`. |

### SigningDocument

The document as its signer reads it with the access code: the document with `current_signer`, `is_signer_access_closed` and `certified_copy`. Once the code is closed, only `id`, `name`, `status` and these three, and `envelope` when asked for. A document its workspace's retention period erased reads with an empty `name`.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | Present in single-resource responses. Example: `"document"`. |
| `id` * | string |  Example: `"id-example"`. |
| `account_id` | string |  Example: `"account-id-example"`. |
| `template_id` | string or null |  Example: `null`. |
| `team_id` | string or null | The team the document is filed under; `null` when everyone in the workspace sees it. Left out for a signer's access code. Example: `null`. |
| `name` * | string |  Example: `"document.pdf"`. |
| `status` * | string | Status code — see GET /v1/documents/statuses. Example: `"metadata_ready"`. |
| `artifacts` | object { `original*`: string (format: uri); `thumbnail`: string (format: uri); `certificated`: string (format: uri); `certificate-page`: string (format: uri); `pades`: string (format: uri); `bundle`: string (format: uri) } | Artifact download URLs keyed by name. Always `original`, plus `thumbnail` once one exists. A certificated document also carries `certificated`, `certificate-page` and `bundle`, and `pades` when it was signed with a digital certificate — the PAdES version holds the signers' ICP-Brasil signatures, which certification flattens out of the certificated PDF. |
| `artifacts.original` * | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/download/original"`. |
| `artifacts.thumbnail` | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/thumbnail"`. |
| `artifacts.certificated` | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/download/certificated"`. |
| `artifacts.certificate-page` | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/download/certificate-page"`. |
| `artifacts.pades` | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/download/pades"`. |
| `artifacts.bundle` | string (format: uri) |  Example: `"https://api.assinafy.com.br/v1/documents/doc1/download/bundle"`. |
| `is_closed` | boolean |  Example: `false`. |
| `signing_url` | string |  Example: `"https://api.assinafy.com.br/v1/sign/doc1"`. |
| `verification_code` | string or null | The code printed on the certificate page. Anyone can check it with `GET /v1/documents/{verification_code}/verify` or on `verification_url`. `null` until the document is `certificated`, and on documents certificated before verification codes existed. Example: `"verification-code-example"`. |
| `verification_url` | string or null (format: uri) | The public verification page for this document. `null` until the document is `certificated`. Example: `"https://www.assinafy.com.br/verificador/a3f1c9e07b2d4e8f9a6c5b1d0e7f3a2c9b8d4e6f"`. |
| `decline_reason` | string or null |  Example: `null`. |
| `declined_by` | [`Signer`](#signer) or null |  |
| `tags` | Array<object { `id`: string; `name`: string; `color`: string or null }> | The workspace's labels on the document. Always empty when the signer reads it with their code. |
| `tags[].id` | string |  |
| `tags[].name` | string |  |
| `tags[].color` | string or null | 6-char hex without leading #. Example: `"ff8800"`. |
| `assignment` | [`Assignment`](#assignment) or null | The document's assignment, or `null` before one is created. The server decides when it is included, whatever `expand` the request sends: the document list, `GET /v1/documents/{documentId}`, the signer's document list and document creation from a template always include it; `/documents/search` and the upload response never do. Only the rename, cancel and team-move responses follow `?expand=assignment`. |
| `pages` | Array<[`DocumentPage`](#documentpage)> | The document's pages. Included on the same responses as `assignment`, and also on the upload response. |
| `awaiting_certification` | boolean | Only on `GET /v1/accounts/{accountId}/documents/search?expand=awaiting_certification`, not in other document lists or webhooks: whether everyone has signed and the document only waits to be certificated. Its `status` is still `pending_signature` then, and becomes `certificating` when the certification starts. |
| `envelope_id` | string or null | Only on `GET /v1/documents/{documentId}?expand=envelope_id` read by the workspace, not in document lists or webhooks, so their payloads keep their shape: the envelope this document is in, or `null` for a document sent on its own, taken out of its envelope, or whose envelope was deleted. Example: `null`. |
| `envelope` | object or null { `id*`: string; `name*`: string } | Only on `GET /v1/documents/{documentId}?expand=envelope` read by the workspace and `GET /v1/sign?expand=envelope` or `GET /v1/signers/{signerId}/document?expand=envelope` read with the signer's code, not in document lists or webhooks: the envelope this document is in, or `null` for a document sent on its own, taken out of its envelope, or whose envelope was deleted. The signer's reads name the envelope their code belongs to even when the code's own document was taken out, since the code still reaches the rest. |
| `envelope.id` * | string |  Example: `"id-example"`. |
| `envelope.name` * | string |  Example: `"Contrato de prestação de serviços"`. |
| `has_contract` | boolean | Only on `GET /v1/documents/{documentId}` read by the workspace, while the environment has contract tracking on: not with a signer's access code, not in document lists or webhooks, and left out when the lookup fails, so a missing key means unknown. Whether `GET /v1/accounts/{accountId}/documents/{documentId}/contract` answers with contract terms, the document's own or those of a contract it amends whose document still exists, so a page can lay out the contract section before reading it. Example: `true`. |
| `created_at` | string (format: date-time) |  Example: `"2026-06-03T03:54:16Z"`. |
| `updated_at` | string (format: date-time) |  Example: `"2026-06-03T03:54:16Z"`. |
| `current_signer` * | [`Signer`](#signer) plus object { `verification_method`: string; `notification_methods`: Array<string> or null; `completed`: boolean; `role`: string (`"approver"`); `allow_handoff`: boolean (`true`) } | This signer. Once the code is closed, only `id`, `verification_method`, `notification_methods` and `completed`. |
| `current_signer.resource` | string | Present in single-resource responses. Example: `"signer"`. |
| `current_signer.id` | string |  Example: `"id-example"`. |
| `current_signer.full_name` | string |  Example: `"John Signer"`. |
| `current_signer.email` | string or null (format: email) |  Example: `"contact@example.com"`. |
| `current_signer.whatsapp_phone_number` | string or null | E.164 format; normalized on save. A number written with `+` is read with the country code it names first, and as Brazilian if it isn't valid there; one without `+` is read as a Brazilian area code and number first. Example: `"00000000000"`. |
| `current_signer.government_id` | string or null | Signer's normalized CPF (11 digits) or CNPJ (14 characters; may be alphanumeric). Example: `"00000000000"`. |
| `current_signer.has_accepted_terms` | boolean |  Example: `false`. |
| `current_signer.language` | string or null (`"pt-BR"`, `"en"`) | The language the signer chose on the signing page, kept for their later signature requests in the workspace and for the e-mails sent to them. `null` until they choose one: their e-mails are then in Brazilian Portuguese. Example: `null`. |
| `current_signer.verification_method` | string | This signature request's verification method. Example: `"Email"`. |
| `current_signer.notification_methods` | Array<string> or null | This signature request's notification methods; `null` on requests stored before they were recorded. Example: `["Email"]`. |
| `current_signer.completed` | boolean | Whether this signer has signed, or this approver approved. Example: `false`. |
| `current_signer.role` | string (`"approver"`) | Only for an approver, who approves or rejects instead of signing and never has `allow_handoff`; left out for a signer. |
| `current_signer.allow_handoff` | boolean (`true`) | Only when the sender lets this signer pass the document to another person (`POST /v1/signers/handoff`); left out otherwise. |
| `is_signer_access_closed` * | boolean | Whether the code is closed. Example: `false`. |
| `require_scroll_to_end` | boolean | Only on `GET /v1/sign` with `?expand=require_scroll_to_end`, while the code is open: whether the document was sent with `require_scroll_to_end`. When `true`, the page holds the signing action until the signer has scrolled the document to its end, then signs with `?scrolled_to_end=true`. Example: `false`. |
| `certified_copy` * | object { `available*`: boolean; `notification_method*`: string or null (`"Email"`, `"Whatsapp"`); `resends_left*`: integer or null } | Whether the signer can ask for the certified copy again (`POST /v1/sign/certified-copy`). |
| `certified_copy.available` * | boolean | Whether it can be asked for; never once its workspace's retention period erases the document. Example: `false`. |
| `certified_copy.notification_method` * | string or null (`"Email"`, `"Whatsapp"`) | The channel it goes on; `null` when there is none. Example: `"Email"`. |
| `certified_copy.resends_left` * | integer or null | WhatsApp re-sends left; `null` for e-mail. Example: `null`. |

### SigningUrl

One entry per signer whose turn has come. The link depends on how the signer gets the invitation: with `Email` it is a page that does not open the document by itself, where the signer asks for their invitation again by e-mail; with `Whatsapp` only it is `null` (the signer has their link in the WhatsApp message). An embedded signer (`embedded: true`) never gets a link: `url` is `null` and the integrator mints an embed session for them instead.

| Property | Type | Description |
| --- | --- | --- |
| `signer_id` | string |  |
| `url` | string or null | See the schema description. `null` for a signer notified only by WhatsApp and for an embedded signer. Example: `"https://app.assinafy.com.br/sign/doc1?email=joe%40example.com"`. |
| `embedded` | boolean | Whether the signer was marked `embedded` when the assignment was created. Example: `false`. |

### StoredDisplaySettings

Where the field sits on the page, as it was sent: a DisplaySettings object, whose numbers come back as text when they were sent as text. Empty (`[]`, an empty text or `null`) for an item with no place on a page, as in a `virtual` assignment.

| Property | Type | Description |
| --- | --- | --- |
| `left` | number or string |  Example: `69`. |
| `top` | number or string |  Example: `282`. |
| `width` | number or string |  Example: `421`. |
| `height` | number or string |  Example: `45.86`. |
| `fontFamily` | string |  Example: `"Arial"`. |
| `fontSize` | number or string |  Example: `22`. |
| `backgroundColor` | string |  Example: `"#D5EBFF"`. |

### Tag

A workspace-scoped label. Names are unique per workspace, whatever their case and accents.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string |  Example: `"tag"`. |
| `id` | string |  Example: `"id-example"`. |
| `name` | string |  Example: `"Contracts"`. |
| `color` | string or null | 6-char hex without leading #. Example: `"ff8800"`. |
| `created_at` | string (format: date-time) |  Example: `"2026-05-14T12:00:00Z"`. |
| `updated_at` | string (format: date-time) |  Example: `"2026-05-14T12:00:00Z"`. |
| `in_use` | boolean | Only when `expand` asks for it, on any tag route: whether a document or template carries the tag, or a template gives it to the documents it creates. In a workspace with teams, asking for it answers `403` to a member who does not see every team. |
| `documents_count` | integer | Only when `expand` asks for it, on any tag route: how many documents carry the tag. In a workspace with teams, asking for it answers `403` to a member who does not see every team. |
| `templates_count` | integer | Only when `expand` asks for it: how many templates carry the tag, of those the member sees (in a workspace with teams, a template filed under a team counts only for its members, the member who created it, owners and credentials that see every team). |
| `default_for_templates_count` | integer | Only when `expand` asks for it: how many templates give the tag to the documents they create, of those the member sees, as `templates_count` counts them. |

### Team

A team of a workspace, for workspaces whose plan includes Teams (others answer creating or changing a team, adding members, and a `team_id` sent, `403` with code `PlanRestricted`; a workspace that loses the feature keeps its teams, still read, unwound and enforced). Its documents and envelopes are seen by its members, or only by their sender, as `visibility` says; its templates by all its members, whatever `visibility` says; owners see every team's.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | Present in single-resource responses. Example: `"team"`. |
| `id` | string |  Example: `"id-example"`. |
| `name` | string |  Example: `"Legal"`. |
| `visibility` | string (`"team"`, `"sender"`) |  Example: `"team"`. |
| `member_ids` | Array<string> | The members' ids, as the member list gives them. |
| `created_at` | string (format: date-time) |  |
| `updated_at` | string (format: date-time) |  |

### TeamCredentialReach

A member's credentials in the workspace and whether each sees every team, not only what the member sees. Assinafy's own apps follow their member, as the dashboard does, and are not listed.

| Property | Type | Description |
| --- | --- | --- |
| `user_id` | string | Only in Add team members. |
| `api_key` | boolean | Whether the member's API key, in this workspace, sees every team; `false` without a key. |
| `oauth_grants` | Array<object { `id`: string; `client`: string or null; `workspace_wide`: boolean }> | The member's active OAuth grants of integrations to this workspace. |
| `oauth_grants[].id` | string |  |
| `oauth_grants[].client` | string or null |  |
| `oauth_grants[].workspace_wide` | boolean | Whether the grant sees every team. |

### Template

A reusable document template.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string |  Example: `"template"`. |
| `id` | string |  Example: `"id-example"`. |
| `team_id` | string or null | The team the template is filed under, all of whose members see it whatever the team's visibility (a `sender` team limits only its documents and envelopes), and under which the documents sent from it go; `null` when everyone in the workspace sees it. Example: `null`. |
| `name` | string |  Example: `"template.pdf"`. |
| `document_name` | string or null | The uploaded file's name. It does not name the documents created from the template: they take the `name` sent to Create from template, or the template's `name`. |
| `message` | string or null | Default invitation message. |
| `status` | string (`"New"`, `"Uploading"`, `"Uploaded"`, `"Processing"`, `"Ready"`, `"Failed"`) | As the list's `status` filter takes it: `Uploading` and `Uploaded` while the file is stored, `Processing` while its pages are read, then `Ready`, or `Failed`. Example: `"Ready"`. |
| `pages` | Array<[`TemplatePage`](#templatepage)> |  |
| `roles` | Array<[`TemplateRole`](#templaterole)> |  |
| `tags` | Array<object { `id`: string; `name`: string; `color`: string or null }> |  |
| `tags[].id` | string |  |
| `tags[].name` | string |  |
| `tags[].color` | string or null | 6-char hex without leading #. Example: `"ff8800"`. |
| `default_document_tags` | Array<object { `id`: string; `name`: string; `color`: string or null }> | Applied to documents created from this template. Always on **Get template**; the other routes return them only with `expand=default_document_tags`. |
| `default_document_tags[].id` | string |  |
| `default_document_tags[].name` | string |  |
| `default_document_tags[].color` | string or null | 6-char hex without leading #. Example: `"ff8800"`. |
| `created_at` | string (format: date-time) |  |
| `updated_at` | string (format: date-time) |  |

### TemplateFieldPlacement

| Property | Type | Description |
| --- | --- | --- |
| `id` | string |  |
| `field_id` | string |  |
| `role_id` | string |  |
| `label` | string |  |
| `display_settings` | [`StoredDisplaySettings`](#storeddisplaysettings) |  |
| `created_at` | string (format: date-time) |  |
| `updated_at` | string (format: date-time) |  |

### TemplatePage

| Property | Type | Description |
| --- | --- | --- |
| `id` | string |  |
| `number` | integer |  Example: `1`. |
| `height` | integer |  Example: `2100`. |
| `width` | integer |  Example: `1275`. |
| `download_url` | string |  |
| `fields` | Array<[`TemplateFieldPlacement`](#templatefieldplacement)> |  |

### TemplateRole

| Property | Type | Description |
| --- | --- | --- |
| `id` | string |  |
| `resource` | string | Only when a role is created or updated. Example: `"template_role"`. |
| `name` | string | The `Editor` role is named `TemplateEditor`. Example: `"TemplateEditor"`. |
| `assignment_type` | string (`"Editor"`, `"Signer"`, `"CopyReceiver"`) |  Example: `"Editor"`. |
| `created_at` | string (format: date-time) |  |
| `updated_at` | string (format: date-time) |  |

### UserWithAccounts

The user and the workspaces they belong to, as their login lists them.

| Property | Type | Description |
| --- | --- | --- |
| `user` | [`AuthUser`](#authuser) |  |
| `accounts` | Array<[`AuthAccount`](#authaccount)> |  |

### WebhookDispatch

A single webhook delivery-history entry.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | Always `activity_dispatching_history` in single-resource responses. Example: `"activity_dispatching_history"`. |
| `id` | string | Dispatch entry ID. Example: `"a1b2c3d4e5f6g7h8i9j0k1l2m3n4o5p6"`. |
| `event` | string or null | Event type that triggered the dispatch; `null` when its activity no longer exists. Example: `"document_ready"`. |
| `activity_id` | integer | Internal activity ID associated with the dispatch. Example: `456`. |
| `endpoint_id` | string or null | ID of the webhook endpoint the delivery was sent to (`null` once that endpoint is deleted). Example: `"endpoint-id-example"`. |
| `endpoint` | string or null | URL that received the request. Example: `"https://example.com/webhook"`. |
| `payload` | object or null; additional values: any | JSON payload sent to the endpoint: a WebhookEvent, its dates (`created_at` too) written here as ISO 8601 text. `null` unless the requester is an owner of the workspace. |
| `delivered` | boolean | Whether delivery succeeded. Example: `true`. |
| `webhook_id` | string or null | The `webhook-id` header of the request: the same on every attempt of this event to this endpoint. Example: `"webhook-id-example"`. |
| `attempt` | integer or null | Which attempt of this event to this endpoint the entry records, counted from 1. Example: `2`. |
| `kind` | string (`"scheduled"`, `"probe"`, `"manual"`) | `scheduled`: the delivery of the event as it happened; `probe`: the one delivery we send to a paused endpoint to see whether it answers; `manual`: asked for through **Retry webhook delivery** or **Send a test delivery**. Example: `"scheduled"`. |
| `will_retry` | boolean | Whether another attempt follows this one. `false` on a delivered entry and on the last attempt of a failed one. Example: `true`. |
| `duration_ms` | integer or null | How long the endpoint took to answer or fail, in milliseconds. `null` when no request was sent (a host that does not resolve, an address that is not public) and on entries recorded before it was measured. Example: `184`. |
| `http_status` | integer or null | HTTP status returned (null if connection failed). Example: `200`. |
| `response_body` | string or null | Endpoint response body; one over 2,000 bytes is cut there and ends in `... (truncated)`. `null` unless the requester is an owner of the workspace. Example: `"OK"`. |
| `error` | string or null | Delivery error message, if any. Example: `null`. |
| `created_at` | string (format: date-time) |  Example: `"2024-01-15T10:30:00Z"`. |
| `updated_at` | string (format: date-time) |  Example: `"2024-01-15T10:30:00Z"`. |

### WebhookEndpoint

A URL that receives the account's webhook events. Every active endpoint subscribed to an event receives it.

| Property | Type | Description |
| --- | --- | --- |
| `resource` | string | Always `activity_event_subscription` in single-resource responses. Example: `"activity_event_subscription"`. |
| `id` | string | Endpoint ID. Example: `"id-example"`. |
| `name` | string or null | Label to tell endpoints apart. Example: `"ERP"`. |
| `url` | string or null (format: uri) | URL that receives the events; `https` is required for a new or changed URL. `null` on an endpoint switched off before it was ever set up. Example: `"https://example.com/webhooks/assinafy"`. |
| `email` | string or null (format: email) | Contact email for delivery-failure notices; `null` as `url`. Example: `"ops@example.com"`. |
| `events` | Array<string> | Event types delivered to this endpoint (see **List webhook event types**). Example: `["document_ready","signer_signed_document"]`. |
| `is_active` | boolean | Whether events are delivered to this endpoint. Example: `true`. |
| `is_held` | boolean | Whether deliveries are paused after 10 failures in a row: we probe the endpoint on a growing schedule and, while it is active, deliver what it missed when it answers (see **Delivery contract**). Sending `url` for an active endpoint, or `is_active: true`, lifts the pause and queues the events it missed oldest first. Example: `false`. |
| `held_since` | integer or null | When the pause began (Unix timestamp, seconds); `null` while deliveries run. Example: `null`. |
| `signing_enabled` | boolean | Whether deliveries carry a `webhook-signature` header (see **Webhook Payloads → Verifying signatures**). Example: `true`. |
| `created_at` | string (format: date-time) |  Example: `"2026-10-01T12:00:00Z"`. |
| `updated_at` | string (format: date-time) |  Example: `"2026-10-01T12:00:00Z"`. |

### WebhookEndpointSecret

An endpoint's signing secret.

| Property | Type | Description |
| --- | --- | --- |
| `secret` | string | Standard Webhooks secret: `whsec_` followed by the base64-encoded key. Example: `"whsec_MfKQ9r8GKYqrTwjUPD8ILPZIo2LaLaSw"`. |

### WebhookEvent

Body of every webhook delivery. Timestamps in the body (`created_at`, and the `*_at` fields of `subject`/`object`) are Unix timestamps in seconds, not the ISO strings the REST responses use. `subject` and `object` are serialized from their current state when the delivery is sent.

| Property | Type | Description |
| --- | --- | --- |
| `id` * | integer | ID of the activity that produced the event. Example: `184467`. |
| `event` * | string | Event type. See **List webhook event types**; `webhook_test` is sent only by **Send a test delivery**. Example: `"signer_viewed_document"`. |
| `message` | string or null | Reserved; currently always `null`. Example: `null`. |
| `payload` | object or Array<any> or null; additional values: any (max items: 0) | Event-specific parameters. Events without parameters can carry `[]` or `null`. |
| `origin` | object or null { `ip`: string; `user-agent`: string } | Where the action came from, when it was triggered by a request. |
| `origin.ip` | string |  Example: `"203.0.113.7"`. |
| `origin.user-agent` | string |  Example: `"Mozilla/5.0"`. |
| `created_at` * | integer | When the event was recorded (Unix timestamp, seconds). Example: `1790000000`. |
| `subject` * | object; additional values: any | Who performed the action: a `User`, `Signer` or `Account` (the endpoint itself in a `webhook_test`; the document itself for `document_expiring`, `document_expired`, `signature_reminder_sent` and an automatic reminder's `signature_requested`), plus a `type` property naming it. An `Account` comes without its members. |
| `object` * | object; additional values: any | What the action was performed on: a `Document`, `Signer` or `Template` with its relations expanded (the endpoint itself in a `webhook_test`), plus a `type` property naming it. |
| `account_id` * | string | ID of the account that owns the event. Example: `"account-id-example"`. |

### WebhookEventType

A subscribable webhook event type.

| Property | Type | Description |
| --- | --- | --- |
| `id` | string | Event type code. Example: `"document_ready"`. |
| `description` | string | When the event is triggered. Example: `"Triggered when the last Signer of the assignment signs the Document."`. |

### WebhookSubscription

An account's webhook subscription configuration.

| Property | Type | Description |
| --- | --- | --- |
| `events` | Array<string> | Event types subscribed for delivery. Example: `["document_ready","document_prepared"]`. |
| `is_active` | boolean | Whether webhook delivery is active. Example: `true`. |
| `is_held` | boolean | Whether deliveries are paused after 10 failures in a row (see **Delivery contract**). Example: `false`. |
| `held_since` | integer or null | When the pause began (Unix timestamp, seconds); `null` while deliveries run. Example: `null`. |
| `url` | string or null | Webhook endpoint URL; `https` is required for a new or changed URL. Example: `"https://example.com?test=1"`. |
| `email` | string or null | Contact email for delivery notices. Example: `"contact@example.com"`. |
| `updated_at` | string or null (format: date-time) |  Example: `"2023-05-10T14:58:24Z"`. |

### WhatsappNotification

A rendered WhatsApp notification sent for an assignment, split into header/body/buttons as the signer would see them.

| Property | Type | Description |
| --- | --- | --- |
| `sent_at` | string (format: date-time) | When the message was sent. Example: `"2026-07-07T12:00:00Z"`. |
| `header` | string |  Example: `"Documento para assinatura: Contrato de Servico"`. |
| `body` | string |  |
| `buttons` | Array<object { `text`: string }> |  |
| `buttons[].text` | string | The button label shown to the signer. Example: `"Abrir documento"`. |
| `phone_number` | string | Recipient phone (E.164). Example: `"00000000000"`. |
| `signer_id` | string |  Example: `"signer-id-example"`. |
