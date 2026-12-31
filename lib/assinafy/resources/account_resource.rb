# frozen_string_literal: true

module Assinafy
  module Resources
    # Accounts (workspaces): CRUD plus the per-account theme, KPI stats, and
    # brand logo (upload/download/delete).
    #
    # See https://api.assinafy.com.br/v1/docs for the Account Object and its
    # related endpoints.
    class AccountResource < BaseResource
      IDENTITY_LIMITS = { 'name' => 255, 'taxpayer_id' => nil, 'phone_number' => 32, 'email' => nil,
                          'municipal_inscription' => 64, 'state_inscription' => 64, 'company' => 255 }.freeze
      ADDRESS_LIMITS  = { 'line1' => 255, 'line2' => 255, 'house_number' => 32, 'neighborhood' => 128,
                          'city' => 128, 'state' => 2, 'postal_code' => 16 }.freeze
      private_constant :IDENTITY_LIMITS, :ADDRESS_LIMITS

      # List the accounts (workspaces) the authenticated user can access.
      # An OAuth application receives only the selected workspace, with no additional scope required.
      #
      # @return [Hash{Symbol=>Array,nil}] `{ data: [Account, ...] }`
      #   (`meta` is omitted: this endpoint sends no pagination headers)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts
      # @example List my accounts
      #   # Request: GET /accounts
      #   client.accounts.list
      #
      #   # Response (unwrapped data payload):
      #   {
      #     data: [
      #       {
      #         'id' => 'account-id',
      #         'name' => 'MT',
      #         'roles' => ['owner'],
      #         'is_delete_allowed' => true,
      #         'created_at' => '2026-05-12T18:05:11Z'
      #       }
      #       # ... (one Hash per accessible account)
      #     ]
      #   }
      def list
        call_list('Failed to list accounts') do
          http_get('accounts')
        end
      end

      # Create a new account (workspace).
      #
      # @param payload [Hash]
      # @option payload [String] :name                    required display name
      # @option payload [String] :notification_sender_type `"User"` or `"Account"`
      # @option payload [String] :primary_color           hex color without `#`
      # @option payload [String] :secondary_color         hex color without `#`
      # @param options [Hash] the same fields as keywords
      # @option options [String] :idempotency_key sent as the Idempotency-Key header; reuse it after a lost
      #   response to get the account created by the first request instead of a second one
      # @return [Hash] the created account (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /accounts
      # @example Create an account
      #   # Request: POST /accounts
      #   # Body: { "name": "Acme Inc." }
      #   client.accounts.create(name: 'Acme Inc.')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'id' => 'account-id',
      #     'name' => 'Acme Inc.',
      #     'primary_color' => nil,
      #     'secondary_color' => nil,
      #     'created_at' => '2026-07-20T15:53:33Z'
      #   }
      def create(payload = {}, **options)
        params, headers = creation_request(payload, options, 'Account payload')
        body = body_params(params)
        require_string(body['name'], 'name', max_length: 255)
        validate_sender_type!(body)

        call('Failed to create account') do
          http_post('accounts', body, headers: headers)
        end
      end

      # Fetch an account by ID (defaults to the client's account).
      # Pass `expand: 'signing_features'` to include current plan gates for signing.
      #
      # @param account_id_override [String, nil]
      # @return [Hash] the account (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @param expand [String, nil] `signing_features` includes plan feature flags
      # @see GET /accounts/{account_id}
      # @example Fetch the current account
      #   # Request: GET /accounts/{account_id}
      #   client.accounts.get
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'id' => 'account-id',
      #     'name' => 'MT',
      #     'primary_color' => nil,
      #     'secondary_color' => nil,
      #     'limits' => { 'webhook_endpoints' => 1 },
      #     'created_at' => '2026-05-12T18:05:11Z'
      #   }
      def get(account_id_override = nil, expand: nil)
        acc_id = account_id(account_id_override)
        unless expand.nil? || expand == 'signing_features'
          raise ValidationError.new('expand must be signing_features')
        end

        call('Failed to fetch account') do
          http_get("accounts/#{acc_id}", { expand: expand })
        end
      end

      # Update an account.
      #
      # @param payload [Hash] `name`, `notification_sender_type` and/or boolean `require_mfa`
      # @note Enabling MFA requires an owner who already uses it (409 OwnerMfaRequired).
      # @param account_id_override [String, nil]
      # @return [Hash] the updated account (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /accounts/{account_id}
      # @example Require MFA for member logins
      #   client.accounts.update(require_mfa: true)
      #   # PUT body {"require_mfa":true}
      #   # => { 'id' => 'account-id', 'name' => 'Acme', 'require_mfa' => true, 'roles' => ['owner'] }
      # @example Rename the current account
      #   # Request: PUT /accounts/{account_id}
      #   # Body: { "name": "Acme Renamed" }
      #   client.accounts.update(name: 'Acme Renamed')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'id' => 'account-id',
      #     'name' => 'Acme Renamed',
      #     'primary_color' => nil,
      #     'secondary_color' => nil,
      #     'created_at' => '2026-07-20T15:53:33Z'
      #   }
      def update(payload, account_id_override = nil)
        acc_id = account_id(account_id_override)
        body   = nullable_body(require_payload(payload, 'Account payload'), %w[primary_color secondary_color])
        raise ValidationError.new('Account payload must change at least one field') if body.empty?

        require_string(body['name'], 'name', max_length: 255) if body.key?('name')
        require_boolean(body['require_mfa'], 'require_mfa') if body.key?('require_mfa')
        validate_sender_type!(body)

        call('Failed to update account') do
          http_put("accounts/#{acc_id}", body)
        end
      end

      # Delete an account. An active paid subscription blocks deletion, together with any pending
      # documents; pass `force: true` to cancel both as part of deletion.
      #
      # @param force [Boolean] cancel the blocking paid subscription and pending documents, then
      #   delete (default false)
      # @param account_id_override [String, nil]
      # @return [nil] the API returns `data: []`; the SDK normalizes this to `nil`
      # @raise [Assinafy::ApiError] on an unsuccessful API response; a blocked deletion answers `400`
      #   with `response_data['restrictions']` codes `ActivePaidSubscription` and `PendingDocuments`
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see DELETE /accounts/{account_id}
      # @example Force-delete a throwaway account
      #   # Request: DELETE /accounts/{account_id}
      #   # Body: { "force": true }
      #   client.accounts.delete(force: true, account_id_override: 'account-id')
      #   # => nil
      def delete(force: false, account_id_override: nil)
        acc_id = account_id(account_id_override)
        force  = require_boolean(force, 'force')

        call_void('Failed to delete account') do
          http_delete("accounts/#{acc_id}", body: body_params(force: force))
        end
      end

      # Fetch the account's public theme (name, brand colors, logo URL).
      #
      # @param account_id_override [String, nil]
      # @return [Hash] `{ 'account_name' =>, 'primary_color' =>, 'secondary_color' =>, 'logo' => }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{account_id}/theme
      # @example Fetch the account theme
      #   # Request: GET /accounts/{account_id}/theme
      #   client.accounts.theme
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'account_name' => 'MT',
      #     'primary_color' => '2072b9',
      #     'secondary_color' => 'ffffff',
      #     'logo' => nil
      #   }
      def theme(account_id_override = nil)
        acc_id = account_id(account_id_override)

        call('Failed to fetch account theme') do
          http_get("accounts/#{acc_id}/theme")
        end
      end

      # Fetch per-account document KPIs.
      #
      # @note Documented in the API reference, but gated on the account's plan:
      #   this route answers 404 where the KPI feature is not enabled.
      # @param granularity [String, nil] `"monthly"` or `"daily"`
      # @param month       [String, nil] e.g. `"2026-06"`; required with daily granularity
      # @param account_id_override [String, nil]
      # @return [Array<Hash>] one KPI entry per period
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{account_id}/stats
      # @example Fetch monthly KPIs
      #   # Request: GET /accounts/{account_id}/stats?granularity=monthly&month=2026-06
      #   client.accounts.stats(granularity: 'monthly', month: '2026-06')
      #
      #   # Response (unwrapped data payload):
      #   [
      #     {
      #       'period' => '2026-06',
      #       'documents_uploaded' => 42,
      #       'documents_sent' => 37,
      #       'signature_requests' => 61,
      #       'signature_requests_notification_email' => 55,
      #       'signature_requests_notification_whatsapp' => 18,
      #       'signature_requests_notification_bypass' => 3,
      #       'signature_requests_verification_email' => 48,
      #       'signature_requests_verification_whatsapp' => 6,
      #       'signature_requests_verification_bypass' => 3,
      #       'signature_requests_verification_digital_certificate' => 4,
      #       'signature_requests_viewed' => 44,
      #       'signature_requests_completed' => 52,
      #       'documents_certified' => 30
      #     }
      #   ]
      def stats(granularity: nil, month: nil, account_id_override: nil)
        acc_id = account_id(account_id_override)
        query  = stats_params(granularity, month)

        call_array('Failed to fetch account stats') do
          http_get("accounts/#{acc_id}/stats", query)
        end
      end

      # Download the account brand logo as raw image bytes.
      #
      # @param account_id_override [String, nil]
      # @return [String] binary image body
      # @raise [Assinafy::ApiError] when no logo is configured (HTTP 404)
      # @see GET /accounts/{account_id}/logo
      # @example Download the logo and save it
      #   # Request: GET /accounts/{account_id}/logo
      #   bytes = client.accounts.download_logo
      #   File.binwrite('logo.png', bytes)
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      def download_logo(account_id_override = nil)
        acc_id = account_id(account_id_override)

        call_binary('Failed to download account logo') do
          http_get("accounts/#{acc_id}/logo")
        end
      end

      # Upload (replace) the account brand logo.
      #
      # @param source [String, Hash] a path to an image, or a Hash with
      #   `:file_path` (path) **or** `:buffer` + `:file_name` (raw bytes).
      # @param account_id_override [String, nil]
      # @return [Hash] the logo's mime_type, version and updated_at
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /accounts/{account_id}/logo
      # @example Upload a PNG logo
      #   # Request: POST /accounts/{account_id}/logo (multipart/form-data)
      #   # Body: file=<binary image/png>
      #   client.accounts.upload_logo('/path/to/logo.png')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'mime_type' => 'image/png',
      #     'version' => 1784562814,
      #     'updated_at' => '2026-07-20T15:53:35Z'
      #   }
      def upload_logo(source, account_id_override = nil)
        acc_id = account_id(account_id_override)
        buffer, file_name = read_source(source)

        call('Failed to upload account logo') do
          http_post("accounts/#{acc_id}/logo", { file: file_part(buffer, file_name) })
        end
      end

      # Delete the account brand logo.
      #
      # @param account_id_override [String, nil]
      # @return [nil] discards the empty data array
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see DELETE /accounts/{account_id}/logo
      # @example Delete the logo
      #   # Request: DELETE /accounts/{account_id}/logo
      #   client.accounts.delete_logo
      #   # => nil
      def delete_logo(account_id_override = nil)
        acc_id = account_id(account_id_override)

        call_void('Failed to delete account logo') do
          http_delete("accounts/#{acc_id}/logo")
        end
      end

      # Read the plan, features, renewal date, document allowance and credit balance.
      # Billing data is unavailable to third-party OAuth applications.
      #
      # @param account_id_override [String, nil]
      # @return [Hash] AccountUsage
      # @raise [Assinafy::ValidationError] on an invalid account ID
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /accounts/{accountId}/usage
      # @example Read the workspace allowance
      #   client.accounts.usage
      #   # Request: GET /accounts/{accountId}/usage (no body)
      #   # => { 'plan' => 'Pro', 'type' => 'plan', 'features' => [],
      #   #      'documents_renewal_date' => '2026-12-01',
      #   #      'balances' => { 'documents' => { 'balance' => 90, 'limit' => 100, 'spent' => 10 },
      #   #                      'credits' => { 'balance' => 40, 'limit' => nil, 'spent' => 5 } } }
      def usage(account_id_override = nil)
        acc_id = account_id(account_id_override)
        call('Failed to fetch account usage') { http_get("accounts/#{acc_id}/usage") }
      end

      # Read the owner's retention setting on an eligible plan.
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] period in months or nil for indefinite retention
      # @raise [Assinafy::ValidationError] on an invalid workspace ID
      # @raise [Assinafy::ApiError] on refusal, including third-party OAuth or plan restrictions
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /accounts/{accountId}/document-retention
      # @example Read the period (no body)
      #   client.accounts.document_retention # => { 'period' => 'P12M' }
      def document_retention(account_id_override = nil)
        path = retention_path(account_id_override)
        call('Failed to fetch document retention') { http_get(path) }
      end

      # Set the period for finished documents, including existing ones. Only owners on eligible plans
      # can change it. Disabling retention does not prevent erasure of already hidden documents.
      # @param period [String, nil] P3M, P6M, P12M, P24M, P60M or explicit nil to disable
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] saved setting
      # @raise [Assinafy::ValidationError] on an invalid workspace ID or period
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see PUT /accounts/{accountId}/document-retention
      # @example Disable retention
      #   # Body: { "period": null }
      #   client.accounts.update_document_retention(nil) # => { 'period' => nil }
      def update_document_retention(period, account_id_override = nil)
        require_one_of(period, %w[P3M P6M P12M P24M P60M], 'period') unless period.nil?
        path = retention_path(account_id_override)
        call('Failed to set document retention') { http_put(path, { period: period }) }
      end

      # List documents hidden by retention, newest first. Owners on any plan can restore them.
      # @param params [Hash] optional positive page and per_page
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] hidden documents and pagination metadata when present
      # @raise [Assinafy::ValidationError] on invalid parameters or workspace ID
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /accounts/{accountId}/document-retention/hidden
      # @example List the first page (query: page=1&per-page=20, no body)
      #   client.accounts.hidden_documents(page: 1, per_page: 20)
      #   # => { data: [{ 'id' => 'doc', 'name' => 'Agreement.pdf',
      #   #                'hidden_on' => '2027-01-08', 'erases_on' => '2027-02-07' }],
      #   #      meta: { current_page: 1, per_page: 20, total: 1, last_page: 1 } }
      def hidden_documents(params = {}, account_id_override = nil)
        path = "#{retention_path(account_id_override)}/hidden"
        query = query_params(require_payload(params, 'Hidden document parameters'))
        reject_unknown_keys!(query, %w[page per-page], 'hidden document parameters')
        query.each { |key, value| require_integer(value, key, 1) }
        call_list('Failed to list hidden documents') { http_get(path, query) }
      end

      # Restore a retention-hidden document to its team and exempt it from future retention.
      # Owners on any plan can restore it until erasure starts. Visible documents stay unchanged.
      # @param document_id [String] hidden document ID
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] document retention status
      # @raise [Assinafy::ValidationError] on invalid IDs
      # @raise [Assinafy::ApiError] on failure, including 410 once erasure starts
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see PUT /accounts/{accountId}/document-retention/hidden/{documentId}/restore
      # @example Restore before erasure (no body)
      #   client.accounts.restore_hidden_document('doc') # => { 'deletes_on' => nil, 'kept' => true }
      def restore_hidden_document(document_id, account_id_override = nil)
        path = "#{retention_path(account_id_override)}/hidden/#{require_id(document_id, 'Document ID')}/restore"
        call('Failed to restore hidden document') { http_put(path) }
      end

      # Read workspace document-alert rules. `editable` identifies owners who can change them.
      # Third-party OAuth applications cannot access this policy.
      #
      # @param account_id_override [String, nil]
      # @return [Hash] NotificationPolicy with all event flags
      # @raise [Assinafy::ValidationError] on an invalid account ID
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /accounts/{accountId}/notification-policy
      # @example Read workspace notification rules
      #   client.accounts.notification_policy
      #   # Request: GET /accounts/{accountId}/notification-policy (no body)
      #   # => { 'editable' => true, 'owners_receive_all' => false, 'events' => {
      #   #   'DocumentCompleted' => true, 'SignerDeclined' => true, 'DocumentCancelled' => true,
      #   #   'DocumentAboutToExpire' => true, 'DocumentExpired' => true, 'DocumentExpirationReset' => true,
      #   #   'DocumentProcessingFailed' => true, 'TemplateProcessingFailed' => true,
      #   #   'SignerWhatsappFailed' => true, 'SignerEmailFailed' => true,
      #   #   'ContractRenewalNotice' => true, 'ContractExpiring' => true,
      #   #   'ContractExpired' => true, 'ContractRenewed' => true, 'SignerViewed' => false,
      #   #   'SignerSigned' => true, 'SignerIdentityReviewRequired' => true } }
      def notification_policy(account_id_override = nil)
        acc_id = account_id(account_id_override)
        call('Failed to fetch notification policy') { http_get("accounts/#{acc_id}/notification-policy") }
      end

      # Merge workspace notification rules. Only owners can write this policy.
      # Disabling identity-review alerts stops push only; its email is always sent.
      # Third-party OAuth applications cannot access this policy.
      #
      # @param payload [Hash] partial `events` map and/or boolean `owners_receive_all`
      # @param account_id_override [String, nil]
      # @return [Hash] the full NotificationPolicy shown by {#notification_policy}
      # @raise [Assinafy::ValidationError] on empty, unknown or invalid fields
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see PUT /accounts/{accountId}/notification-policy
      # @example Stop signer-viewed alerts
      #   client.accounts.update_notification_policy(events: { SignerViewed: false }, owners_receive_all: true)
      #   # Request: PUT /accounts/{accountId}/notification-policy
      #   # Body: { "events": { "SignerViewed": false }, "owners_receive_all": true }
      #   # Response: the full policy from #notification_policy with owners_receive_all true.
      def update_notification_policy(payload, account_id_override = nil)
        acc_id = account_id(account_id_override)
        raw = require_payload(payload, 'Notification policy').transform_keys(&:to_s)
        validate_notification_policy!(raw)
        call('Failed to update notification policy') do
          http_put("accounts/#{acc_id}/notification-policy", body_params(raw))
        end
      end

      # List allowed embedding origins, oldest first. Requires embedded signing on the plan;
      # OAuth applications cannot manage origins.
      #
      # @param account_id_override [String, nil]
      # @return [Array<Hash>] EmbedOrigin objects
      # @raise [Assinafy::ValidationError] on an invalid account ID
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /accounts/{accountId}/embed-origins
      # @example List embedding origins
      #   client.accounts.list_embed_origins
      #   # Request: GET /accounts/{accountId}/embed-origins (no body)
      #   # => [{ 'id' => 'origin-id', 'origin' => 'https://app.example.com',
      #   #       'created_at' => '2026-11-04T12:05:00Z' }]
      def list_embed_origins(account_id_override = nil)
        acc_id = account_id(account_id_override)
        call_array('Failed to list embed origins') { http_get("accounts/#{acc_id}/embed-origins") }
      end

      # Allow an exact HTTPS origin to embed signing pages. HTTP is accepted only for localhost
      # and 127.0.0.1. At most ten origins are allowed; requires the plan feature and non-OAuth auth.
      #
      # @param origin [String] scheme://host[:port], optionally with a trailing slash
      # @param account_id_override [String, nil]
      # @return [Hash] created EmbedOrigin
      # @raise [Assinafy::ValidationError] on an invalid origin or account ID
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see POST /accounts/{accountId}/embed-origins
      # @example Allow the application's origin
      #   client.accounts.create_embed_origin('https://app.example.com')
      #   # Request: POST /accounts/{accountId}/embed-origins
      #   # Body: { "origin": "https://app.example.com" }
      #   # => { 'id' => 'origin-id', 'origin' => 'https://app.example.com',
      #   #      'created_at' => '2026-11-04T12:05:00Z' }
      def create_embed_origin(origin, account_id_override = nil)
        acc_id = account_id(account_id_override)
        validate_embed_origin!(origin)
        call('Failed to create embed origin') do
          http_post("accounts/#{acc_id}/embed-origins", body_params(origin: origin))
        end
      end

      # Replace one allowed origin, retaining its ID. The same restrictions as {#create_embed_origin} apply.
      #
      # @param origin_id [String]
      # @param origin [String] exact allowed origin
      # @param account_id_override [String, nil]
      # @return [Hash] updated EmbedOrigin
      # @raise [Assinafy::ValidationError] on an invalid origin or ID
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see PUT /accounts/{accountId}/embed-origins/{originId}
      # @example Replace an embedding origin
      #   client.accounts.update_embed_origin('origin-id', 'https://new.example.com')
      #   # Request: PUT /accounts/{accountId}/embed-origins/origin-id
      #   # Body: { "origin": "https://new.example.com" }
      #   # => { 'id' => 'origin-id', 'origin' => 'https://new.example.com',
      #   #      'created_at' => '2026-11-04T12:05:00Z' }
      def update_embed_origin(origin_id, origin, account_id_override = nil)
        acc_id = account_id(account_id_override)
        oid = require_id(origin_id, 'Origin ID')
        validate_embed_origin!(origin)
        call('Failed to update embed origin') do
          http_put("accounts/#{acc_id}/embed-origins/#{oid}", body_params(origin: origin))
        end
      end

      # Remove an allowed origin. Removing the last origin prevents new embed sessions.
      # Requires embedded signing on the plan; OAuth applications cannot manage origins.
      #
      # @param origin_id [String]
      # @param account_id_override [String, nil]
      # @return [nil] the empty success payload is discarded
      # @raise [Assinafy::ValidationError] on an invalid ID
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see DELETE /accounts/{accountId}/embed-origins/{originId}
      # @example Stop allowing an origin
      #   client.accounts.delete_embed_origin('origin-id')
      #   # Request: DELETE /accounts/{accountId}/embed-origins/origin-id (no body)
      #   # Response data: []; SDK return: nil
      def delete_embed_origin(origin_id, account_id_override = nil)
        acc_id = account_id(account_id_override)
        oid = require_id(origin_id, 'Origin ID')
        call_void('Failed to delete embed origin') { http_delete("accounts/#{acc_id}/embed-origins/#{oid}") }
      end

      # Workspace owner only. Before the first save, all fields (including nested address fields) are null.
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] account identity
      # @raise [ValidationError] for an invalid account ID
      # @raise [ApiError, NetworkError] on request failure, including 403 for OAuth applications
      # @see GET /accounts/{accountId}/customer
      # @example No body
      #   client.accounts.identity
      #   # => { 'name' => nil, 'taxpayer_id' => nil, 'address' => { 'line1' => nil, 'city' => nil } }
      def identity(account_id_override = nil)
        path = "accounts/#{account_id(account_id_override)}/customer"
        call('Failed to fetch account identity') { http_get(path) }
      end

      # The first save requires name, taxpayer_id, phone_number, email and an address with line1,
      # house_number, neighborhood and postal_code. Later writes accept partial changes.
      # @param payload [Hash] identity fields to set; `address['state']` is the two-letter code
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] saved identity
      # @raise [ValidationError] for invalid fields or account ID
      # @raise [ApiError, NetworkError] on request failure, including 403 for OAuth applications
      # @see PUT /accounts/{accountId}/customer
      # @example Body {"email":"owner@example.com"}
      #   client.accounts.update_identity(email: 'owner@example.com')
      #   # => { 'id' => 'identity', 'name' => 'Example', 'email' => 'owner@example.com' }
      def update_identity(payload, account_id_override = nil)
        body = require_payload(payload).transform_keys(&:to_s)
        reject_unknown_keys!(body, IDENTITY_LIMITS.keys + %w[address], 'identity fields')
        raise ValidationError.new('Provide at least one identity field') if body.empty?

        body.except('address').each { |key, value| require_string(value, key, max_length: IDENTITY_LIMITS[key]) }
        Utils.require_email(body['email']) if body.key?('email')
        validate_address!(body['address']) if body.key?('address')
        path = "accounts/#{account_id(account_id_override)}/customer"
        call('Failed to update account identity') { http_put(path, body) }
      end

      # @param user_id [String] workspace member ID
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] team visibility of the member's API key and OAuth grants
      # @raise [ValidationError] for invalid IDs
      # @raise [ApiError, NetworkError] on request failure, including 403 for OAuth applications
      # @see GET /accounts/{accountId}/members/{userId}/credentials
      # @example No body
      #   client.accounts.member_credentials('member')
      #   # => { 'api_key' => false,
      #   #      'oauth_grants' => [{ 'id' => 'grant', 'client' => 'App', 'workspace_wide' => true }] }
      def member_credentials(user_id, account_id_override = nil)
        path = credentials_path(user_id, account_id_override)
        call('Failed to fetch credential reach') { http_get(path) }
      end

      # Owners can set whether an existing credential sees every team. False restores member visibility.
      # @param user_id [String] workspace member ID
      # @param payload [Hash] api_key boolean and/or oauth_grants map of grant IDs to booleans
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] updated visibility flags
      # @raise [ValidationError] for invalid IDs or flags
      # @raise [ApiError, NetworkError] on request failure, including 403 for OAuth applications
      # @see PUT /accounts/{accountId}/members/{userId}/credentials
      # @example Body {"api_key":false,"oauth_grants":{"grant":false}}
      #   client.accounts.update_member_credentials('member', api_key: false, oauth_grants: { 'grant' => false })
      #   # => { 'api_key' => false,
      #   #      'oauth_grants' => [{ 'id' => 'grant', 'client' => 'App', 'workspace_wide' => false }] }
      def update_member_credentials(user_id, payload, account_id_override = nil)
        path = credentials_path(user_id, account_id_override)
        body = require_payload(payload).transform_keys(&:to_s)
        reject_unknown_keys!(body, %w[api_key oauth_grants], 'credential fields')
        require_boolean(body['api_key'], 'api_key') if body.key?('api_key')
        grants = require_payload(body.fetch('oauth_grants', {}), 'oauth_grants')
        raise ValidationError.new('Provide a credential to update') if !body.key?('api_key') && grants.empty?

        grants.each do |id, enabled|
          require_id(id, 'Grant ID')
          require_boolean(enabled, 'Grant reach')
        end
        call('Failed to update credential reach') { http_put(path, body) }
      end

      private

      def retention_path(override)
        "accounts/#{account_id(override)}/document-retention"
      end

      def credentials_path(user_id, override)
        "accounts/#{account_id(override)}/members/#{require_id(user_id, 'User ID')}/credentials"
      end

      def validate_address!(address)
        values = require_payload(address, 'address').transform_keys(&:to_s)
        reject_unknown_keys!(values, ADDRESS_LIMITS.keys, 'address fields')
        raise ValidationError.new('Provide at least one address field') if values.empty?

        values.each { |key, value| require_string(value, key, max_length: ADDRESS_LIMITS[key]) }
      end

      def validate_notification_policy!(body)
        events = body['events']
        if (body.keys - %w[events owners_receive_all]).any? ||
           (!body.key?('owners_receive_all') && (events.nil? || events == {}))
          raise ValidationError.new('Notification policy requires events and/or owners_receive_all')
        end

        require_boolean(body['owners_receive_all'], 'owners_receive_all') if body.key?('owners_receive_all')
        return unless body.key?('events')

        require_payload(events, 'Notification policy events')
        codes = UserResource::DOCUMENT_EMAIL_CODES | UserResource::PUSH_PREFERENCE_CODES
        require_preferences(events, codes, 'Notification policy events') unless events.empty?
      end

      def validate_embed_origin!(origin)
        uri = URI.parse(require_string(origin, 'Embed origin'))
        secure = uri.is_a?(URI::HTTPS) || (uri.is_a?(URI::HTTP) && %w[localhost
                                                                      127.0.0.1].include?(uri.host.to_s.downcase))
        valid = secure && uri.host && !uri.host.include?('*') && (1..65_535).cover?(uri.port) &&
                ['', '/'].include?(uri.path) && !uri.userinfo && !uri.query && !uri.fragment
        return if valid

        raise ValidationError.new('Embed origin must be an exact HTTPS origin (HTTP is allowed only on localhost)')
      rescue URI::InvalidURIError
        raise ValidationError.new('Embed origin must be a valid origin URL')
      end

      def validate_sender_type!(body)
        return unless body.key?('notification_sender_type')

        require_one_of(body['notification_sender_type'], %w[User Account], 'notification_sender_type')
      end
    end
  end
end
