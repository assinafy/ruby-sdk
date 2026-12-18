# frozen_string_literal: true

module Assinafy
  module Resources
    # Signer-authenticated views over a signer's assigned documents.
    #
    # Authentication varies by endpoint (verified against the live API):
    #
    # - {#current}/{#document}, {#sign_multiple}, {#decline_multiple} require the
    #   `signer-access-code` URL parameter.
    # - {#list} and {#search} authenticate as the signer: they require the access
    #   code and never send workspace credentials. The same routes also accept
    #   workspace credentials; use {#list_as_workspace} / {#search_as_workspace} for that.
    # - {#download} requires the signer access code and serves only the original.
    #
    # See https://api.assinafy.com.br/v1/docs#signer for the full
    # documentation of these endpoints.
    class SignerDocumentResource < BaseResource
      # Fetch the signer's "current" document (the one referenced by the access code).
      #
      # Resolves the document, assignment, and current signer directly from the
      # access code; it does not require code verification or data confirmation.
      # The shape mirrors the signing endpoints, and `assignment.items` is
      # filtered to only the current signer's items.
      #
      # @param signer_id          [String]
      # @param signer_access_code [String]
      # @param expand [String, Array<String>, nil] envelope to include its id and name
      # @return [Hash] the document (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /signers/{signer_id}/document
      # @example Fetch the document tied to an access code
      #   doc = client.signer_documents.current('signer-id', signer_access_code: 'signer-access-code')
      #
      #   # => {
      #   #   "id"             => "document-id",
      #   #   "account_id"     => "account-id",
      #   #   "name"           => "my_document.pdf",
      #   #   "status"         => "metadata_ready",
      #   #   "artifacts"      => { "original" => "https://...", "thumbnail" => "https://..." },
      #   #   "is_closed"      => false,
      #   #   "signing_url"    => "https://app.assinafy.com.br/sign/doc1",
      #   #   "decline_reason" => nil,
      #   #   "declined_by"    => nil,
      #   #   "created_at"     => "2023-07-21T13:43:17Z",
      #   #   "updated_at"     => "2023-07-21T13:43:17Z",
      #   #   "is_signer_access_closed" => false,
      #   #   "certified_copy" => { "available" => false, "notification_method" => "Email",
      #   #                         "resends_left" => nil },
      #   #   "current_signer" => { "id" => "signer-id", "full_name" => "Signer Name",
      #   #                         "email" => "signer@example.com", "completed" => false,
      #   #                         "verification_method" => "Email", "notification_methods" => ["Email"] },
      #   #   "assignment"     => { "id" => "1", "method" => "virtual", "items" => [{ ... }] }
      #   #   # ... (see docs for full shape)
      #   # }
      #   # Once the signer's access has closed, only the status remains:
      #   # => { "id" => "document-id", "name" => "my_document.pdf", "status" => "certificated",
      #   #      "is_signer_access_closed" => true,
      #   #      "certified_copy" => { "available" => true, "notification_method" => "Email",
      #   #                            "resends_left" => nil },
      #   #      "current_signer" => { "completed" => true } }
      def current(signer_id, signer_access_code:, expand: nil)
        sid         = require_id(signer_id, 'Signer ID')
        access_code = require_signer_access_code(signer_access_code)
        expansion = expansions(expand, %w[envelope])

        call('Failed to fetch signer document') do
          http_get("signers/#{sid}/document", { signer_access_code: access_code, expand: expansion },
                   workspace_auth: false)
        end
      end

      alias document current

      # List all documents the signer has access to, with pagination metadata,
      # authenticated with the signer access code only (no workspace credentials).
      #
      # @param signer_id          [String]
      # @param params             [Hash] documented `page`, `per_page` and `envelope_id` (only the members
      #   of this envelope) query parameters
      # @param signer_access_code [String] required; may also be given as `params[:signer_access_code]`
      # @return [Hash{Symbol=>Array,Hash}] `{ data: [...], meta: { current_page:, per_page:, total:, last_page: } }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input, including a nil or blank access code
      # @see GET /signers/{signer_id}/documents
      # @example List the signer's documents with pagination
      #   page = client.signer_documents.list('signer-id',
      #                                       { page: 1, per_page: 15 },
      #                                       signer_access_code: 'signer-access-code')
      #
      #   # => {
      #   #   data: [
      #   #     {
      #   #       "id"         => "document-id",
      #   #       "account_id" => "account-id",
      #   #       "name"       => "my_document.pdf",
      #   #       "status"     => "metadata_ready",
      #   #       "assignment" => { "id" => "1", "method" => "virtual", "signers" => [{ ... }],
      #   #                         "items" => [{ ... }], "summary" => { "signer_count" => 2, ... } },
      #   #       "artifacts"  => { "original" => "https://...", "thumbnail" => "https://..." },
      #   #       "pages"      => [{ "id" => "...", "number" => 1, "height" => 1, "width" => 1,
      #   #                          "download_url" => "https://..." }],
      #   #       "is_readable" => true,
      #   #       "is_closed"  => false
      #   #       # ... (see docs for full shape)
      #   #     }
      #   #   ],
      #   #   meta: { current_page: 1, per_page: 15, total: 1, last_page: 1 }
      #   # }
      def list(signer_id, params = {}, signer_access_code: nil)
        sid                = require_id(signer_id, 'Signer ID')
        query, access_code = signer_query(params, signer_access_code)

        call_list('Failed to list signer documents') do
          http_get("signers/#{sid}/documents", query.merge(signer_access_code: access_code),
                   workspace_auth: false)
        end
      end

      # List a signer's documents with the workspace credentials (API key or Bearer token)
      # instead of the signer access code. Only the signer view includes is_readable.
      #
      # @param signer_id [String]
      # @param params    [Hash] documented `page`, `per_page` and `envelope_id` (only the members of this
      #   envelope) query parameters
      # @return [Hash{Symbol=>Array,Hash}] `{ data: [...], meta: { current_page:, per_page:, total:, last_page: } }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid input, or when `params` carries a signer access code
      # @see GET /signers/{signer_id}/documents
      # @example
      #   client.signer_documents.list_as_workspace('signer-id', { page: 1, per_page: 15 })
      #   # Request: GET /signers/{signer_id}/documents?page=1&per-page=15 (X-Api-Key header)
      #   # => { data: [{ "id" => "document-id", "name" => "contract.pdf", ... }],
      #   #      meta: { current_page: 1, per_page: 15, total: 1, last_page: 1 } }
      def list_as_workspace(signer_id, params = {})
        sid = require_id(signer_id, 'Signer ID')

        call_list('Failed to list signer documents') do
          http_get("signers/#{sid}/documents", workspace_query(params))
        end
      end

      # Lightweight search over the signer's documents, authenticated with the
      # signer access code only (no workspace credentials).
      #
      # @param signer_id          [String]
      # @param query              [String, nil] optional free-text search term; nil omits `search`
      # @param params             [Hash] optional query parameters, such as `envelope_id` (only the members
      #   of this envelope)
      # @param signer_access_code [String] required; may also be given as `params[:signer_access_code]`
      # @return [Hash{Symbol=>Array,Hash}] `{ data: [...], meta: {..} | nil }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input, including a nil or blank access code
      # @see GET /signers/{signer_id}/documents/search
      # @example Search the signer's documents
      #   page = client.signer_documents.search('signer-id', 'contract', signer_access_code: 'signer-access-code')
      #
      #   # Request: GET /signers/{signer_id}/documents/search?search=contract&signer-access-code=...
      #   # => {
      #   #   data: [
      #   #     { "id" => "document-id", "account_id" => "account-id", "name" => "contract.pdf",
      #   #       "status" => "pending_signature", "template_id" => nil,
      #   #       "artifacts" => { "original" => "https://...", "thumbnail" => "https://..." },
      #   #       "is_closed" => false, "signing_url" => "https://...", "tags" => []
      #   #       # ... search returns the lightweight document shape (no embedded assignment)
      #   #     }
      #   #   ]
      #   # }
      def search(signer_id, query = nil, params = {}, signer_access_code: nil)
        sid                  = require_id(signer_id, 'Signer ID')
        filters, access_code = signer_query(params, signer_access_code)
        require_string(query, 'Search query') unless query.nil?

        call_list('Failed to search signer documents') do
          http_get("signers/#{sid}/documents/search",
                   filters.merge({ search: query, signer_access_code: access_code }.compact),
                   workspace_auth: false)
        end
      end

      # Search a signer's documents with the workspace credentials instead of the
      # signer access code. Same response as {#search}.
      #
      # @param signer_id [String]
      # @param query     [String, nil] optional free-text search term; nil omits `search`
      # @param params    [Hash] optional query parameters, such as `envelope_id` (only the members of this
      #   envelope)
      # @return [Hash{Symbol=>Array,Hash}] `{ data: [...], meta: {..} | nil }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid input, or when `params` carries a signer access code
      # @see GET /signers/{signer_id}/documents/search
      # @example
      #   client.signer_documents.search_as_workspace('signer-id', 'contract')
      #   # Request: GET /signers/{signer_id}/documents/search?search=contract (X-Api-Key header)
      #   # => { data: [{ "id" => "document-id", "name" => "contract.pdf", ... }] }
      def search_as_workspace(signer_id, query = nil, params = {})
        sid = require_id(signer_id, 'Signer ID')
        require_string(query, 'Search query') unless query.nil?

        call_list('Failed to search signer documents') do
          http_get("signers/#{sid}/documents/search", workspace_query(params).merge({ search: query }.compact))
        end
      end

      # Sign multiple virtual-method documents in a single call.
      #
      # Each document must be prepared for the "virtual" signature method.
      # @param scrolled_to_end [Boolean, nil] true only after scrolling to the end of every listed document
      #
      # @param document_ids       [Array<String>]
      # @param signer_access_code [String]
      # @return [Array] empty array on success (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /signers/documents/sign-multiple
      # @example Sign two documents at once
      #   client.signer_documents.sign_multiple(%w[document-1 document-2],
      #                                             signer_access_code: 'signer-access-code')
      #
      #   # Request body the SDK sends:
      #   #   { "document_ids": ["document-1", "document-2"] }
      #
      #   # => []
      def sign_multiple(document_ids, signer_access_code:, scrolled_to_end: nil)
        ids = require_array(document_ids, 'Document IDs').map { |id| require_id(id, 'Document ID') }
        query = signing_query(signer_access_code, scrolled_to_end)

        call_array('Failed to sign documents') do
          http_put('signers/documents/sign-multiple', { document_ids: ids }, query, workspace_auth: false)
        end
      end

      # Decline multiple documents in a single call.
      #
      # @param document_ids       [Array<String>]
      # @param decline_reason     [String]
      # @param signer_access_code [String]
      # @return [Array] empty array on success (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /signers/documents/decline-multiple
      # @example Decline two documents with a reason
      #   client.signer_documents.decline_multiple(%w[document-1 document-2],
      #                                            decline_reason: 'Unfavorable terms.',
      #                                            signer_access_code: 'signer-access-code')
      #
      #   # Request body the SDK sends:
      #   #   { "document_ids": ["document-1", "document-2"], "decline_reason": "Unfavorable terms." }
      #
      #   # => []
      def decline_multiple(document_ids, decline_reason:, signer_access_code:)
        ids         = require_array(document_ids, 'Document IDs').map { |id| require_id(id, 'Document ID') }
        reason      = require_string(decline_reason, 'Decline reason', max_length: 2000)
        access_code = require_signer_access_code(signer_access_code)

        call_array('Failed to decline documents') do
          http_put('signers/documents/decline-multiple',
                   body_params(document_ids: ids, decline_reason: reason),
                   { signer_access_code: access_code }, workspace_auth: false)
        end
      end

      # Download a signer's original document. Certified copies use {#download_certified_copy}.
      #
      # @param signer_id [String]
      # @param document_id [String]
      # @param artifact_name [String] only `original` is served to a signer
      # @param signer_access_code [String] required; no workspace credentials are transmitted
      # @return [String] binary PDF bytes
      # @raise [Assinafy::ValidationError] on invalid IDs, artifact or access code
      # @raise [Assinafy::ApiError] on an unsuccessful response, including unavailable artifacts
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /signers/{signerId}/documents/{documentId}/download/{artifactName}
      # @example Download the original (no request body)
      #   client.signer_documents.download('signer-id', 'document-id', signer_access_code: 'access-code')
      #   # GET /signers/signer-id/documents/document-id/download/original?signer-access-code=access-code
      #   # => "%PDF-1.7..." # binary String
      def download(signer_id, document_id, artifact_name = 'original', signer_access_code:)
        sid = require_id(signer_id, 'Signer ID')
        did = require_id(document_id, 'Document ID')
        art = require_one_of(artifact_name, %w[original], 'artifact')

        code = require_signer_access_code(signer_access_code)

        call_binary('Failed to download signer document') do
          http_get("signers/#{sid}/documents/#{did}/download/#{art}",
                   { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Send the certified copy to the contact used during signing, including after the code closes.
      # Email allows one resend per two minutes and ten per day; Whatsapp allows one per request.
      #
      # @param signer_access_code [String]
      # @param document_id [String, nil] another document in the code's envelope
      # @return [Hash] available, notification_method, nullable resends_left and masked sent_to
      # @raise [Assinafy::ValidationError] on an invalid code or document ID
      # @raise [Assinafy::ApiError] when unavailable or rate limited
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see POST /sign/certified-copy
      # @example Request a new 30-minute link with signer-only authentication
      #   client.signer_documents.send_certified_copy(signer_access_code: 'access-code', document_id: 'document-id')
      #   # POST /sign/certified-copy?signer-access-code=access-code
      #   # Body: { 'document_id' => 'document-id' }
      #   # => { 'available' => true, 'notification_method' => 'Email',
      #   #      'resends_left' => nil, 'sent_to' => 's***@example.com' }
      def send_certified_copy(signer_access_code:, document_id: nil)
        code = require_signer_access_code(signer_access_code)
        require_id(document_id, 'Document ID') unless document_id.nil?

        call('Failed to send certified copy') do
          http_post('sign/certified-copy', body_params(document_id: document_id),
                    { signer_access_code: code }, workspace_auth: false)
        end
      end

      # Download a certified PDF with the token from a completion or resend message.
      # Completion links last seven days and replacement links last 30 minutes.
      # An expired link raises ApiError (302). A missing PAdES version raises ApiError (404).
      #
      # @param token [String] 64 lowercase hexadecimal characters
      # @param pades [Boolean] request the PAdES variant, when available
      # @return [String] binary PDF bytes
      # @raise [Assinafy::ValidationError] on an invalid token or pades flag
      # @raise [Assinafy::ApiError] on an expired link or unavailable artifact
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /signers/downloads/{token}
      # @see GET /signers/downloads/{token}/pades
      # @example Download using the link token alone (no request body)
      #   client.signer_documents.download_certified_copy(token, pades: true)
      #   # GET /signers/downloads/{token}/pades
      #   # => "%PDF-1.7..." # binary String
      def download_certified_copy(token, pades: false)
        link_token = require_id(token, 'Download token')
        unless link_token.match?(/\A[a-f0-9]{64}\z/)
          raise ValidationError.new('Download token must contain 64 lowercase hexadecimal characters')
        end

        require_boolean(pades, 'pades')
        path = "signers/downloads/#{link_token}"
        path += '/pades' if pades

        call_binary('Failed to download certified copy') { http_get(path, {}, workspace_auth: false) }
      end

      # Send a fresh certified-copy link using a known expired download token.
      # Uses the same contact and resend limits as {#send_certified_copy}.
      #
      # @param token [String] download-link token
      # @return [Hash] available, notification_method, nullable resends_left and masked sent_to
      # @raise [Assinafy::ValidationError] on an invalid token
      # @raise [Assinafy::ApiError] on an unknown link, unavailable copy or rate limit
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see POST /signers/downloads/{token}/resend
      # @example Request a replacement link without workspace credentials (no body)
      #   client.signer_documents.resend_certified_copy('download-token')
      #   # POST /signers/downloads/download-token/resend
      #   # => { 'available' => true, 'notification_method' => 'Email',
      #   #      'resends_left' => nil, 'sent_to' => 's***@example.com' }
      def resend_certified_copy(token)
        link_token = require_id(token, 'Download token')

        call('Failed to resend certified copy') do
          http_post("signers/downloads/#{link_token}/resend", workspace_auth: false)
        end
      end

      private

      def signer_query(params, explicit_code)
        query = require_payload(params, 'Signer document query parameters').dup
        embedded_codes = [
          query.delete(:signer_access_code),
          query.delete('signer_access_code'),
          query.delete('signer-access-code')
        ].compact
        raw_code = explicit_code.nil? ? embedded_codes.first : explicit_code

        [query, require_signer_access_code(raw_code)]
      end

      def workspace_query(params)
        query = require_payload(params, 'Signer document query parameters')
        if query.keys.any? { |key| %w[signer_access_code signer-access-code].include?(key.to_s) }
          raise ValidationError.new('Workspace requests must not carry a signer access code')
        end

        query
      end
    end
  end
end
