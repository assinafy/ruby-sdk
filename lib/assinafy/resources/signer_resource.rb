# frozen_string_literal: true

module Assinafy
  module Resources
    # Signer management. Covers both:
    #
    # - Account-scoped CRUD on signers (authenticated as a workspace user).
    # - Signer self-service endpoints (authenticated via `signer-access-code`).
    #
    # See https://api.assinafy.com.br/v1/docs#signer for the full
    # documentation of these endpoints.
    class SignerResource < BaseResource
      EMAIL_REGEX     = Utils::EMAIL_PATTERN
      SIGNATURE_TYPES = %w[signature initial].freeze
      SIGNATURE_CONTENT_TYPES = %w[image/png image/jpeg].freeze
      private_constant :SIGNATURE_CONTENT_TYPES

      # Validate and normalize a payload accepted by {#create} without sending
      # a request. Useful for preflighting multi-step workflows before they
      # create any remote resources.
      #
      # @param payload [Hash]
      # @option payload [String] :full_name             required
      # @option payload [String] :email                 optional, validated when present
      # @option payload [String] :whatsapp_phone_number optional
      # @option payload [String] :phone                 alias for :whatsapp_phone_number
      # @option payload [String] :government_id         CPF/CNPJ; required for DigitalCertificate signers
      # @return [Hash] normalized request body
      # @raise [ValidationError] when the payload is malformed
      # @see #create
      # @example Preflight a signer without making an API request
      #   body = client.signers.validate_create!(
      #     full_name: 'Example Signer', email: 'signer@example.com'
      #   )
      #   # => { "full_name" => "Example Signer", "email" => "signer@example.com" }
      def validate_create!(payload)
        signer_payload(payload, require_full_name: true)
      end

      # Create a signer in the workspace.
      #
      # @param payload [Hash]
      # @option payload [String] :full_name             required
      # @option payload [String] :email                 optional, validated when present
      # @option payload [String] :whatsapp_phone_number optional
      # @option payload [String] :phone                 alias for :whatsapp_phone_number
      # @option payload [String] :government_id         CPF/CNPJ; required for DigitalCertificate signers
      # @param account_id_override [String, nil]
      # @return [Hash] signer object (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @param options [Hash] the same fields as keywords
      # @option options [String] :idempotency_key sent as the Idempotency-Key header; reuse it after a lost
      #   response to get the signer created by the first request instead of a second one
      # @see POST /accounts/{account_id}/signers
      # @example Create a signer
      #   signer = client.signers.create(full_name: 'Example Signer', email: 'signer@example.com')
      #
      #   # Request body the SDK sends (nil/omitted optional fields are stripped):
      #   #   {
      #   #     "full_name": "Example Signer",
      #   #     "email": "signer@example.com"
      #   #   }
      #
      #   # => {
      #   #   "resource"              => "signer",
      #   #   "id"                    => "signer-id",
      #   #   "full_name"             => "Example Signer",
      #   #   "email"                 => "signer@example.com",
      #   #   "whatsapp_phone_number" => nil,
      #   #   "government_id"         => nil,
      #   #   "has_accepted_terms"    => false
      #   # }
      def create(payload = {}, account_id_override = nil, **options)
        params, headers = creation_request(payload, options, 'Signer payload')
        body   = validate_create!(params)
        acc_id = account_id(account_id_override)

        @logger.info('Creating signer')

        call('Failed to create signer') do
          http_post("accounts/#{acc_id}/signers", body, headers: headers)
        end
      end

      # Fetch a signer by ID.
      #
      # @param signer_id           [String]
      # @param account_id_override [String, nil]
      # @return [Hash] signer object (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{account_id}/signers/{signer_id}
      # @example Fetch a signer by ID
      #   signer = client.signers.get('signer-id')
      #
      #   # => {
      #   #   "resource"              => "signer",
      #   #   "id"                    => "signer-id",
      #   #   "full_name"             => "Example Signer",
      #   #   "email"                 => "signer@example.com",
      #   #   "whatsapp_phone_number" => nil,
      #   #   "government_id"         => nil,
      #   #   "has_accepted_terms"    => false
      #   # }
      def get(signer_id, account_id_override = nil)
        acc_id = account_id(account_id_override)
        sid    = require_id(signer_id, 'Signer ID')

        call('Failed to fetch signer') do
          http_get("accounts/#{acc_id}/signers/#{sid}")
        end
      end

      # List signers in the workspace, with pagination metadata.
      #
      # @param params [Hash] query parameters (`search`, `sort`, `page`, `per_page`); sort by `full_name` or
      #   `updated_at`, with a leading `-` for descending order
      # @param account_id_override [String, nil]
      # @return [Hash{Symbol=>Array,Hash}] `{ data: [...], meta: { ... } }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{account_id}/signers
      # @example List signers, page 1, 3 per page
      #   result = client.signers.list(page: 1, per_page: 3)
      #
      #   # => {
      #   #   data: [
      #   #     {
      #   #       "id"                    => "signer-id",
      #   #       "full_name"             => "Example Signer",
      #   #       "email"                 => "signer@example.com",
      #   #       "whatsapp_phone_number" => nil,
      #   #       "government_id"         => nil,
      #   #       "has_accepted_terms"    => false
      #   #     }
      #   #     # ... (one Hash per signer)
      #   #   ],
      #   #   meta: { current_page: 1, per_page: 3, total: 4, last_page: 2 }
      #   # }
      def list(params = {}, account_id_override = nil)
        acc_id = account_id(account_id_override)

        call_list('Failed to list signers') do
          http_get("accounts/#{acc_id}/signers", params)
        end
      end

      # Partially update a signer. Omitted fields are left unchanged. Updating
      # `email` or `whatsapp_phone_number` is rejected while that channel is
      # verified on an in-flight document; changing an unverified channel rotates
      # its access and verification codes.
      # Explicit nil or empty String clears email, WhatsApp number or government ID.
      #
      # @param signer_id           [String]
      # @param payload             [Hash]
      # @option payload [String] :full_name
      # @option payload [String, nil] :email
      # @option payload [String, nil] :whatsapp_phone_number E.164; normalized on save
      # @option payload [String, nil] :phone alias for `:whatsapp_phone_number`; the canonical key wins when both
      #   are given, even when it is nil
      # @option payload [String, nil] :government_id CPF (digits) or CNPJ (may be alphanumeric); normalized on save
      # @option payload [Boolean, nil] :cancel_previous_links true stops the links already sent through a changed
      #   email or number from opening the document without a code, and counts the new contact as the one
      #   invited. A signer who has signed keeps their link. Nothing is sent: resend the notification to deliver the
      #   new link. Not valid while clearing one
      # @param account_id_override [String, nil]
      # @return [Hash] updated signer object (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /accounts/{account_id}/signers/{signer_id}
      # @example Update a signer's full name and government ID
      #   signer = client.signers.update('signer-id', full_name: 'Updated Signer',
      #                                                government_id: '00000000000')
      #
      #   # Request body the SDK sends (omitted fields are not nulled):
      #   #   { "full_name": "Updated Signer", "government_id": "00000000000" }
      #
      #   # => {
      #   #   "resource"              => "signer",
      #   #   "id"                    => "signer-id",
      #   #   "full_name"             => "Updated Signer",
      #   #   "email"                 => "signer@example.com",
      #   #   "whatsapp_phone_number" => nil,
      #   #   "government_id"         => "00000000000",
      #   #   "has_accepted_terms"    => false
      #   # }
      def update(signer_id, payload, account_id_override = nil)
        acc_id = account_id(account_id_override)
        sid    = require_id(signer_id, 'Signer ID')
        body   = signer_payload(payload, require_full_name: false)

        call('Failed to update signer') do
          http_put("accounts/#{acc_id}/signers/#{sid}", body)
        end
      end

      # Delete a signer.
      #
      # @param signer_id           [String]
      # @param account_id_override [String, nil]
      # @return [nil] the SDK returns nil on success (response body is discarded)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see DELETE /accounts/{account_id}/signers/{signer_id}
      # @example Delete a signer
      #   client.signers.delete('signer-id')
      #   # => nil
      def delete(signer_id, account_id_override = nil)
        acc_id = account_id(account_id_override)
        sid    = require_id(signer_id, 'Signer ID')

        call_void('Failed to delete signer') do
          http_delete("accounts/#{acc_id}/signers/#{sid}")
        end
      end

      # Convenience: find a signer by email using the documented `search` query
      # parameter, then do a case-insensitive client-side match. Walks every
      # result page (using a fixed page size; the API clamps `per-page` to its
      # own maximum) until a match is found or the pages are exhausted. Returns
      # `nil` when no returned signer matches. API errors still propagate.
      #
      # @param email               [String]
      # @param account_id_override [String, nil]
      # @return [Hash, nil] the matching signer object, or nil when none matches
      # @raise [ValidationError] on an invalid email or workspace ID
      # @raise [ApiError, NetworkError] on request failure
      # @see #list
      # @example Find a signer by email
      #   signer = client.signers.find_by_email('signer@example.com')
      #
      #   # Internally pages through GET /accounts/{account_id}/signers?search=...&per-page=50
      #   # and returns the single matching signer Hash (case-insensitive on email):
      #   # => {
      #   #   "id"                    => "signer-id",
      #   #   "full_name"             => "Example Signer",
      #   #   "email"                 => "signer@example.com",
      #   #   "whatsapp_phone_number" => nil,
      #   #   "government_id"         => nil,
      #   #   "has_accepted_terms"    => false
      #   # }
      #   #
      #   # => nil # when no returned signer matches
      def find_by_email(email, account_id_override = nil)
        Utils.require_email(email)
        target = email.downcase
        page   = 1

        loop do
          result = list({ search: email, page: page, per_page: 50 }, account_id_override)
          match  = result[:data].find { |signer| signer['email'].to_s.downcase == target }
          return match if match

          meta = result[:meta]
          break unless meta && meta[:last_page] && page < meta[:last_page]

          page += 1
        end
        nil
      end

      # Read the verified participant's role and transfer scope.
      # @param signer_access_code [String] participant credential
      # @return [Hash] role (signer or approver) and handoff, a SignerReplacementPreview or nil when unavailable
      # @raise [ValidationError] on a missing or invalid code
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see GET /signers/workflow
      # @example
      #   client.signers.workflow(signer_access_code: code) # GET with signer-access-code, no body
      #   # => { 'role' => 'signer', 'handoff' => { 'documents' => [{ 'id' => 'doc', 'name' => 'contract.pdf' }],
      #   #      'channels' => ['Email'], 'credits' => 0 } }
      def workflow(signer_access_code:)
        code = require_signer_access_code(signer_access_code)
        call('Failed to read participant workflow') do
          http_get('signers/workflow', { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Record a verified approver's decision without signing. Use assignments.decline to reject.
      # @param signer_access_code [String] approver credential
      # @param scrolled_to_end [Boolean, nil] explicit declaration from the review screen
      # @return [Array] empty when the review is recorded
      # @raise [ValidationError] on an invalid code or declaration
      # @raise [ApiError, NetworkError] on request failure, including 409 if the review is no longer pending
      # @see POST /signers/approve
      # @example
      #   client.signers.approve(signer_access_code: code, scrolled_to_end: true)
      #   # POST body: { "scrolled_to_end": true }
      #   # => []
      def approve(signer_access_code:, scrolled_to_end: nil)
        code = require_signer_access_code(signer_access_code)
        require_boolean(scrolled_to_end, 'scrolled_to_end') unless scrolled_to_end.nil?
        call('Failed to approve document') do
          http_post('signers/approve', body_params(scrolled_to_end: scrolled_to_end),
                    { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Transfer the pending documents once. The previous links expire on success.
      # @param signer_access_code [String] verified signer's credential
      # @param document_ids [Array<String>] pending IDs from workflow, in order
      # @param full_name [String] new recipient
      # @param reason [String] up to 255 characters
      # @param email [String, nil] recipient address for Email
      # @param whatsapp_phone_number [String, nil] recipient number for Whatsapp
      # @return [Array] empty when the documents are transferred
      # @raise [ValidationError] on invalid code, IDs, name, contact details or reason
      # @raise [ApiError, NetworkError] on request failure, including 409 if pending documents changed
      # @see POST /signers/handoff
      # @example
      #   client.signers.handoff(signer_access_code: code, document_ids: ['doc'], full_name: 'Alex Lee',
      #     reason: 'New contact', email: 'alex@example.com')
      #   # POST body: { "document_ids": ["doc"], "full_name": "Alex Lee",
      #   #              "reason": "New contact", "email": "alex@example.com" }
      #   # => []
      def handoff(signer_access_code:, document_ids:, full_name:, reason:, email: nil, whatsapp_phone_number: nil)
        code = require_signer_access_code(signer_access_code)
        if email.nil? && whatsapp_phone_number.nil?
          raise ValidationError.new('Handoff requires email or whatsapp_phone_number')
        end

        Utils.require_email(email, max_length: 255) unless email.nil?
        require_string(whatsapp_phone_number, 'WhatsApp number') unless whatsapp_phone_number.nil?
        body = body_params(document_ids:          unique_ids!(document_ids, 'document_ids'),
                           full_name:             require_string(full_name, 'Full name', max_length: 255),
                           reason:                require_string(reason, 'Reason', max_length: 255),
                           email:                 email,
                           whatsapp_phone_number: whatsapp_phone_number)
        call('Failed to transfer pending documents') do
          http_post('signers/handoff', body, { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Fetch the authenticated signer's own profile (signer-access-code auth).
      #
      # @param signer_access_code [String]
      # @return [Hash] signer object plus self-only fields (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /signers/self
      # @example Fetch the signer's own profile
      #   me = client.signers.self_data(signer_access_code: 'signer-access-code')
      #
      #   # => {
      #   #   "resource"              => "signer",
      #   #   "id"                    => "signer-id",
      #   #   "full_name"             => "Signer Name",
      #   #   "email"                 => "signer@example.com",
      #   #   "whatsapp_phone_number" => "+15555550100",
      #   #   "government_id"         => nil,
      #   #   "has_accepted_terms"    => false,
      #   #   "verification_method"   => "Email",
      #   #   "has_signature"         => false, # self-only field
      #   #   "has_initial"           => false, # self-only field
      #   #   "is_signature_reusable" => false  # self-only field
      #   # }
      def self_data(signer_access_code:)
        code = require_signer_access_code(signer_access_code)

        call('Failed to fetch signer self') do
          http_get('signers/self', { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Read the signer's biometric verification state. Only an absent or Expired
      # session can start again. InReview permits signing while account review
      # holds certification; Declined or Abandoned needs a new document and assignment.
      #
      # @param signer_access_code [String]
      # @return [Hash] can_start, status, url, expires_at and completed_at (nullable except can_start)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on a missing or invalid access code
      # @see GET /signers/identity-verification
      # @example Read state with signer-only authentication
      #   client.signers.identity_verification(signer_access_code: 'signer-access-code')
      #   # GET /signers/identity-verification?signer-access-code=signer-access-code (no body)
      #   # => { 'can_start' => false, 'status' => 'Pending',
      #   #      'url' => 'https://verify.assinafy.com.br/c/session-id#t=token-placeholder',
      #   #      'expires_at' => '2026-10-16T13:00:00Z', 'completed_at' => nil }
      #   # The URL is a bearer link: open it intact, including its fragment; never log or cache it.
      def identity_verification(signer_access_code:)
        code = require_signer_access_code(signer_access_code)

        call('Failed to fetch signer identity verification') do
          http_get('signers/identity-verification', { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Record explicit biometric-processing consent and open the hosted verification
      # session. Restart is allowed only after Expired; it incurs no additional fee.
      #
      # @param consent [Boolean] must be true, supplied explicitly by the signer
      # @param signer_access_code [String]
      # @return [Hash] id, hosted capture url and nullable expires_at
      # @raise [Assinafy::ApiError] on failure; 400 when a session already exists and is not Expired
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on missing consent or an invalid access code
      # @see POST /signers/identity-verification
      # @example Start with signer-only authentication after collecting consent
      #   client.signers.start_identity_verification(consent: true, signer_access_code: 'signer-access-code')
      #   # POST /signers/identity-verification?signer-access-code=signer-access-code
      #   # Body: { 'consent' => true }
      #   # => { 'id' => 'verification-id',
      #   #      'url' => 'https://verify.assinafy.com.br/c/session-id#t=token-placeholder',
      #   #      'expires_at' => '2026-10-16T13:00:00Z' }
      #   # Redirect to url unchanged, including its fragment; never log or cache the bearer link.
      def start_identity_verification(consent:, signer_access_code:)
        raise ValidationError.new('Biometric processing requires explicit consent: true') unless consent == true

        code = require_signer_access_code(signer_access_code)

        call('Failed to start signer identity verification') do
          http_post('signers/identity-verification', body_params(consent: consent),
                    { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Accept the platform's terms of use as the signer.
      #
      # The `signer-access-code` is sent as the documented query parameter (the
      # `signerAccessCode` security scheme is `in: query`), consistent with every
      # other signer-authenticated endpoint. This operation has no request body.
      #
      # @param signer_access_code [String]
      # @return [Hash] full_name, email and has_accepted_terms
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /signers/accept-terms
      # @example Accept the terms of use
      #   result = client.signers.accept_terms(signer_access_code: 'signer-access-code')
      #
      #   # Request: PUT /signers/accept-terms?signer-access-code=signer-access-code
      #   # Body: none
      #
      #   # => { "full_name" => "Example Signer", "email" => "signer@example.com",
      #   #      "has_accepted_terms" => true }
      def accept_terms(signer_access_code:)
        code = require_signer_access_code(signer_access_code)

        call('Failed to accept signer terms') do
          http_put('signers/accept-terms', nil, { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Stop automatic email reminders for this signing request. For an envelope,
      # this stops them for the whole envelope. Manual and deadline notices continue.
      # Repeating the request has no additional effect.
      #
      # @param signer_access_code [String]
      # @return [Array] empty Array on success
      # @raise [Assinafy::ApiError] when the request is unavailable or signer access has closed
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on an invalid access code
      # @see PUT /signers/stop-reminders
      # @example Stop automatic reminders with signer-only authentication
      #   client.signers.stop_reminders(signer_access_code: 'signer-access-code')
      #   # PUT /signers/stop-reminders?signer-access-code=signer-access-code
      #   # Body: none
      #   # => []
      def stop_reminders(signer_access_code:)
        code = require_signer_access_code(signer_access_code)

        call_array('Failed to stop signer reminders') do
          http_put('signers/stop-reminders', nil, { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Choose the signing page and message language for this and later requests in the workspace.
      # @param language [String] pt-BR or en, including regional variants such as en-US
      # @param signer_access_code [String] signer credential, available before verification
      # @return [Hash] saved language
      # @raise [ValidationError] for an invalid code or language
      # @raise [ApiError, NetworkError] on request failure
      # @see PUT /signers/language
      # @example Query signer-access-code=code, body {"language":"en-US"}
      #   client.signers.set_language('en-US', signer_access_code: 'code')
      #   # => { 'language' => 'en' }
      def set_language(language, signer_access_code:)
        code = require_signer_access_code(signer_access_code)
        unless require_string(language, 'Language').match?(/\A(?:pt|en)(?:-[a-z]{2})?\z/i)
          raise ValidationError.new('Language must be pt-BR, en or a regional variant')
        end

        call('Failed to save signer language') do
          http_put('signers/language', { language: language }, { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Verify the signer's Email or Whatsapp one-time code.
      #
      # @param verification_code  [String]
      # @param signer_access_code [String]
      # @return [Array, nil] empty Array; nil for older no-data responses
      # @raise [Assinafy::ApiError] on an unsuccessful API response, including 409 when the signer was
      #   replaced or their contact changed and the code no longer counts
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /verify
      # @example Verify the signer's email with a one-time code
      #   result = client.signers.verify_email(
      #     verification_code:  '123456',
      #     signer_access_code: 'signer-access-code'
      #   )
      #
      #   # Request: POST /verify?signer-access-code=signer-access-code
      #   # Body: { "verification-code": "123456" }
      #
      #   # Response: { "status": 200, "data": [], "message": "Code verified successfully" }
      #   # => []
      def verify_email(verification_code:, signer_access_code:)
        verification = require_string(verification_code, 'Verification code')
        code         = require_signer_access_code(signer_access_code)

        call('Failed to verify signer email') do
          http_post(
            'verify',
            body_params(verification_code: verification),
            { signer_access_code: code },
            workspace_auth: false
          )
        end
      end

      # Confirm the contact used by the assignment and optionally accept terms. Certificate signers
      # must do both before opening GET /sign. The API reads only email, whatsapp_phone_number and
      # has_accepted_terms, so those are the only keys sent.
      #
      # @param document_id [String]
      # @param payload [Hash] email, whatsapp_phone_number (or its phone alias) and has_accepted_terms
      # @param signer_access_code [String]
      # @return [Array, nil] empty Array on success; nil when the response carries no data
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /documents/{documentId}/signers/confirm-data
      # @example Confirm contact and terms using only the signer access code
      #   client.signers.confirm_data('document-id',
      #     { email: 'signer@example.com', has_accepted_terms: true }, signer_access_code: 'access-code')
      #   # PUT /documents/document-id/signers/confirm-data?signer-access-code=access-code
      #   # Body: { 'email' => 'signer@example.com', 'has_accepted_terms' => true }
      #   # => []
      def confirm_data(document_id, payload, signer_access_code:)
        doc_id = require_id(document_id, 'Document ID')
        raw    = require_payload(payload).transform_keys(&:to_s)
        code   = require_signer_access_code(signer_access_code)
        raw['whatsapp_phone_number'] = raw['phone'] unless raw.key?('whatsapp_phone_number')
        body = body_params(raw.slice('email', 'whatsapp_phone_number', 'has_accepted_terms'))
        Utils.require_email(body['email']) if body.key?('email')
        require_string(body['whatsapp_phone_number'], 'WhatsApp number') if body.key?('whatsapp_phone_number')
        require_boolean(body['has_accepted_terms'], 'has_accepted_terms') if body.key?('has_accepted_terms')

        call('Failed to confirm signer data') do
          http_put("documents/#{doc_id}/signers/confirm-data", body,
                   { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Upload the signer's signature image, PNG or JPEG. The request body is raw image bytes.
      #
      # @param content            [String] raw image bytes
      # @param signer_access_code [String]
      # @param type               [String] `signature` or `initial`
      # @param content_type       [String] `image/png` or `image/jpeg`
      # @param reuse              [Boolean, nil] when true, marks the signature as
      #   reusable for future documents (documented `reuse` query flag)
      # @return [Array, nil] empty Array; nil for older no-data responses
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /signature
      # @example Upload a PNG signature image
      #   bytes  = File.binread('signature.png')
      #   client.signers.upload_signature(
      #     bytes,
      #     signer_access_code: 'signer-access-code',
      #     type:               'signature',
      #     content_type:       'image/png'
      #   )
      #
      #   # The SDK sends the RAW image bytes as the body, with
      #   # Content-Type: image/png and ?signer-access-code=...&type=signature query params.
      #
      #   # => []
      def upload_signature(content, signer_access_code:, type: 'signature', content_type: 'image/png', reuse: nil)
        unless content.is_a?(String) && !content.empty?
          raise ValidationError.new('Signature content must be a non-empty String')
        end

        require_one_of(content_type, SIGNATURE_CONTENT_TYPES, 'Signature content type')
        require_boolean(reuse, 'reuse') unless reuse.nil?
        sig_type = signature_type(type)
        code     = require_signer_access_code(signer_access_code)

        call('Failed to upload signer signature') do
          http_post('signature', content, { signer_access_code: code, type: sig_type, reuse: reuse },
                    workspace_auth: false, headers: { 'Content-Type' => content_type })
        end
      end

      # Download the signer's signature image as raw bytes.
      #
      # @param signer_access_code [String]
      # @param type               [String] `signature` or `initial`
      # @return [String] binary image body (ASCII-8BIT), e.g. raw PNG bytes
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /signature/{type}
      # @example Download and save the signer's signature image
      #   png = client.signers.download_signature(
      #     signer_access_code: 'signer-access-code',
      #     type:               'signature'
      #   )
      #
      #   # The SDK returns the raw response body as binary bytes (Content-Type: image/png):
      #   # => "\x89PNG\r\n\x1A\n..." # ASCII-8BIT String
      #   File.binwrite('signature.png', png)
      def download_signature(signer_access_code:, type: 'signature')
        sig_type = signature_type(type)
        code     = require_signer_access_code(signer_access_code)

        call_binary('Failed to download signer signature') do
          http_get("signature/#{sig_type}", { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Read the signing workspace's brand using the signer's access code.
      #
      # @param signer_access_code [String]
      # @return [Hash] account_name, primary_color, secondary_color and nullable logo URL
      # @raise [Assinafy::ValidationError] on an invalid access code
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /sign/theme
      # @example Read branding (no body, no workspace credentials)
      #   client.signers.theme(signer_access_code: 'access-code')
      #   # GET /sign/theme?signer-access-code=access-code
      #   # => { 'account_name' => 'Example Workspace', 'primary_color' => 'aabbcc',
      #   #      'secondary_color' => 'ffffff', 'logo' => 'https://api.assinafy.com.br/v1/sign/logo' }
      def theme(signer_access_code:)
        code = require_signer_access_code(signer_access_code)

        call('Failed to read signing theme') do
          http_get('sign/theme', { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Download the signing workspace's logo with signer-only authentication.
      #
      # @param signer_access_code [String]
      # @return [String] binary image bytes
      # @raise [Assinafy::ValidationError] on an invalid access code
      # @raise [Assinafy::ApiError] on an unsuccessful API response, including 404 without a logo
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /sign/logo
      # @example Download branding (no request body)
      #   client.signers.download_logo(signer_access_code: 'access-code')
      #   # GET /sign/logo?signer-access-code=access-code
      #   # => "PNG image bytes" # binary String
      def download_logo(signer_access_code:)
        code = require_signer_access_code(signer_access_code)

        call_binary('Failed to download signing logo') do
          http_get('sign/logo', { signer_access_code: code }, workspace_auth: false)
        end
      end

      private

      SIGNER_KEY_ALIASES = { 'full_name' => 'name', 'whatsapp_phone_number' => 'phone' }.freeze
      private_constant :SIGNER_KEY_ALIASES

      # An alias is read only when its canonical key is absent (on create, also
      # when it is nil), so an update's explicit nil clears the field instead
      # of being replaced by the alias.
      def signer_payload(payload, require_full_name:)
        p = signer_fields(require_payload(payload, 'Signer payload').transform_keys(&:to_s), require_full_name)

        require_string(p['full_name'], 'full_name', max_length: 255) if require_full_name || p.key?('full_name')

        Utils.require_email(p['email']) unless p['email'].nil? || (!require_full_name && p['email'] == '')
        %w[whatsapp_phone_number government_id].each do |key|
          raise ValidationError.new("#{key} must be a String") unless p[key].nil? || p[key].is_a?(String)
        end

        if p['whatsapp_phone_number'].to_s.length > 255
          raise ValidationError.new('whatsapp_phone_number must be at most 255 characters')
        end

        validate_link_cancellation!(p)

        nullable_body(p, require_full_name ? [] : %w[email whatsapp_phone_number government_id])
      end

      def validate_link_cancellation!(fields)
        cancel = fields['cancel_previous_links']
        require_boolean(cancel, 'cancel_previous_links') unless cancel.nil?
        return unless cancel && fields.slice('email', 'whatsapp_phone_number').values.any? { |v| v.to_s.strip.empty? }

        raise ValidationError.new('cancel_previous_links requires a new contact, not a cleared one')
      end

      def signer_fields(raw, create)
        keys = %w[full_name email whatsapp_phone_number government_id]
        keys << 'cancel_previous_links' unless create
        keys.each_with_object({}) do |key, fields|
          source = key
          source = SIGNER_KEY_ALIASES.fetch(key, key) if create ? raw[key].nil? : !raw.key?(key)
          fields[key] = raw[source] if raw.key?(source)
        end
      end

      def signature_type(type)
        require_one_of(type, SIGNATURE_TYPES, 'Signature type')
      end
    end
  end
end
