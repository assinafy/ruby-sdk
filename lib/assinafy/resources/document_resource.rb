# frozen_string_literal: true

module Assinafy
  module Resources
    # Document upload, retrieval, download, lifecycle, and verification.
    #
    # See https://api.assinafy.com.br/v1/docs#document for the full
    # documentation of these endpoints.
    class DocumentResource < BaseResource
      READY_STATUSES   = %w[metadata_ready pending_signature pending_identity_review certificating certificated].freeze
      FAILED_STATUSES  = %w[failed rejected_by_signer rejected_by_user expired].freeze
      ARTIFACT_TYPES   = %w[original certificated certificate-page bundle pades].freeze
      UPLOAD_EXTENSIONS = %w[.pdf .doc .docx .odt].freeze
      WORKSPACE = Object.new.freeze
      TEMPLATE_OPTIONS = %w[require_signature_image hide_signers hide_signer_count].freeze
      private_constant :UPLOAD_EXTENSIONS, :WORKSPACE, :TEMPLATE_OPTIONS

      # Upload a PDF, or a Word or OpenDocument text file (`.doc`, `.docx`, `.odt`) that the API
      # converts to PDF, and create a document.
      #
      # @param source [String, Hash] either a path to the file on disk, or a
      #   Hash with `:file_path` (path) **or** `:buffer` + `:file_name` (raw bytes).
      # @param options [Hash]
      # @option options [String] :account_id override the client default
      # @option options [String] :team_id restrict the upload to this team
      # @option options [String] :idempotency_key sent as the Idempotency-Key header; reuse it after a lost
      #   response to get the document created by the first request instead of a second one
      # @return [Hash] document object
      # @raise [Assinafy::ValidationError] on invalid input, an empty file or an unsupported format
      # @raise [Assinafy::ApiError]        on a non-2xx response
      #
      # @see POST /accounts/{account_id}/documents
      # @example Upload a PDF from disk
      #   # Request: POST /accounts/{account_id}/documents (multipart/form-data)
      #   # Body: file=<binary application/pdf>
      #   client.documents.upload('/tmp/customer_agreement.pdf')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'resource' => 'document',
      #     'id' => 'document-id',
      #     'account_id' => 'account-id',
      #     'template_id' => nil,
      #     'name' => 'customer_agreement.pdf',
      #     'status' => 'uploaded',
      #     'artifacts' => {
      #       'original' => 'https://api.assinafy.com.br/v1/documents/<id>/download/original'
      #     },
      #     'is_closed' => false,
      #     'signing_url' => 'https://app.assinafy.com.br/sign/document-id',
      #     'verification_code' => nil,
      #     'verification_url' => nil,
      #     'decline_reason' => nil,
      #     'declined_by' => nil,
      #     'tags' => [],
      #     'created_at' => '2026-06-05T21:21:12Z',
      #     'updated_at' => '2026-06-05T21:21:13Z',
      #     'pages' => []
      #   }
      # @example Restrict an in-memory upload from creation
      #   # Multipart parts: file=<binary application/pdf>, team_id=legal
      #   client.documents.upload(buffer: pdf_bytes, file_name: 'in_memory.pdf', team_id: 'legal')
      #   # => { 'id' => 'document-id', 'team_id' => 'legal', 'status' => 'uploaded', ... }
      # @example Upload once even when the first response is lost
      #   # Header: Idempotency-Key: upload-1
      #   client.documents.upload('/tmp/customer_agreement.pdf', idempotency_key: 'upload-1')
      #   # => { 'id' => 'document-id', ... } # the same document when repeated with this key
      # @example Upload a Word file; the document is stored as a PDF
      #   # Body: file=<binary application/vnd.openxmlformats-officedocument.wordprocessingml.document>
      #   client.documents.upload('/tmp/customer_agreement.docx')
      #   # => { 'resource' => 'document', 'id' => 'document-id', 'status' => 'uploaded', ... }
      # @note The SDK enforces the file extension and 25 MB limit; the API
      #   performs authoritative file-structure validation.
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      def upload(source, options = {})
        options = require_payload(options, 'Upload options').transform_keys(&:to_s)
        if source.is_a?(Hash)
          %w[idempotency_key team_id].each do |key|
            options[key] = source.fetch(key.to_sym) { source.fetch(key, nil) } unless options.key?(key)
          end
        end
        headers = idempotency_headers(options['idempotency_key'])
        team_id = options['team_id']
        require_id(team_id, 'Team ID') unless team_id.nil?
        buffer, file_name = read_source(source, max_bytes: MAX_UPLOAD_BYTES)
        validate_document_source!(buffer, file_name, UPLOAD_EXTENSIONS)

        acc_id = account_id(options['account_id'])

        @logger.info("Uploading document (#{buffer.bytesize} bytes)")

        payload = { file: file_part(buffer, file_name), team_id: team_id }.compact

        document = call('Document upload failed') do
          http_post("accounts/#{acc_id}/documents", payload, headers: headers)
        end

        document_id = uploaded_document_id(document)

        @logger.info("Document uploaded: #{document_id}")
        document
      end

      # List documents for an account.
      #
      # @param params [Hash] `status`, `method`, `search`, `sort`, `tags`, `envelope_id`, `page`, `per_page`.
      #   Supply status and tags as arrays or comma-separated strings. Match any status and all tag IDs.
      # @param account_id_override [String, nil]
      # @return [Hash{Symbol=>Array,Hash}] `{ data: [...], meta: { current_page:, per_page:, total:, last_page: } }`
      #
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{account_id}/documents
      # @example List the first page of documents
      #   # Request: GET /accounts/{account_id}/documents?per-page=3
      #   client.documents.list(per_page: 3)
      #
      #   # Response (unwrapped data payload):
      #   {
      #     data: [
      #       {
      #         'id' => 'document-id-3',
      #         'account_id' => 'account-id',
      #         'template_id' => nil,
      #         'name' => 'customer_agreement.pdf',
      #         'status' => 'metadata_ready',
      #         'artifacts' => {
      #           'original' => 'https://api.assinafy.com.br/v1/documents/1031ff84.../download/original',
      #           'thumbnail' => 'https://api.assinafy.com.br/v1/documents/1031ff84.../thumbnail'
      #         },
      #         'is_closed' => false,
      #         'signing_url' => 'https://app.assinafy.com.br/sign/document-id-3',
      #         'decline_reason' => nil,
      #         'declined_by' => nil,
      #         'tags' => [],
      #         'assignment' => nil,
      #         'pages' => [
      #           { 'id' => 'page-id-2', 'number' => 1, 'height' => 1651,
      #             'width' => 1275, 'download_url' => 'https://api.assinafy.com.br/v1/documents/.../download' }
      #         ],
      #         'created_at' => '2026-06-05T20:50:31Z',
      #         'updated_at' => '2026-06-05T20:50:34Z'
      #       }
      #       # ... (one Hash per document)
      #     ],
      #     meta: { current_page: 1, per_page: 3, total: 14, last_page: 5 }
      #   }
      def list(params = {}, account_id_override = nil)
        acc_id = account_id(account_id_override)
        query  = document_filters(params)

        call_list('Failed to list documents') do
          http_get("accounts/#{acc_id}/documents", query)
        end
      end

      # Lightweight search over an account's documents (id/name/status/artifacts),
      # without the heavier per-document detail returned by {#list}.
      #
      # @param query [String, nil] optional free-text search term; nil omits `search`
      # @param params [Hash] filters from {#list}, plus expand: 'awaiting_certification'
      # @param account_id_override [String, nil]
      # @return [Hash{Symbol=>Array,Hash}] `{ data: [...], meta: {..} | nil }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{account_id}/documents/search
      # @example Search documents by name
      #   # Request: GET /accounts/{account_id}/documents/search?search=contract&expand=awaiting_certification
      #   client.documents.search('contract', expand: 'awaiting_certification')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     data: [
      #       {
      #         'awaiting_certification' => false,
      #         'id' => 'document-id-2',
      #         'account_id' => 'account-id',
      #         'template_id' => nil,
      #         'name' => 'contract.pdf',
      #         'status' => 'metadata_ready',
      #         'artifacts' => { 'original' => 'https://...', 'thumbnail' => 'https://...' },
      #         'is_closed' => false,
      #         'signing_url' => 'https://app.assinafy.com.br/sign/103b0253...',
      #         'tags' => [],
      #         'created_at' => '2026-07-20T15:53:37Z',
      #         'updated_at' => '2026-07-20T15:53:41Z'
      #       }
      #       # ... (one Hash per matching document)
      #     ]
      #   }
      def search(query = nil, params = {}, account_id_override = nil)
        acc_id = account_id(account_id_override)
        filters = document_filters(params, 'Document search parameters')
        filters['expand'] = expansions(filters['expand'], %w[awaiting_certification])
        require_string(query, 'Search query') unless query.nil?

        call_list('Failed to search documents') do
          http_get("accounts/#{acc_id}/documents/search", query.nil? ? filters : filters.merge('search' => query))
        end
      end

      # List the catalog of document status codes.
      #
      # @return [Array<Hash>] each entry has `code` and a `deletable` flag
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /documents/statuses
      # @example List status codes
      #   # Request: GET /documents/statuses
      #   client.documents.statuses
      #
      #   # Response (unwrapped data payload):
      #   [
      #     { 'code' => 'uploading', 'deletable' => false },
      #     { 'code' => 'uploaded', 'deletable' => false },
      #     { 'code' => 'metadata_processing', 'deletable' => false },
      #     { 'code' => 'metadata_ready', 'deletable' => true },
      #     { 'code' => 'expired', 'deletable' => true },
      #     { 'code' => 'certificating', 'deletable' => false },
      #     { 'code' => 'certificated', 'deletable' => false },
      #     { 'code' => 'rejected_by_signer', 'deletable' => true },
      #     { 'code' => 'pending_signature', 'deletable' => true },
      #     { 'code' => 'pending_identity_review', 'deletable' => true },
      #     { 'code' => 'rejected_by_user', 'deletable' => true },
      #     { 'code' => 'failed', 'deletable' => true }
      #   ]
      def statuses
        call_array('Failed to list document statuses') do
          http_get('documents/statuses')
        end
      end

      # Fetch a document by ID.
      #
      # @param document_id [String]
      # @return [Hash] document object (includes `assignment` once one exists, else nil)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @param expand [String, Array<String>, nil] `envelope_id`, `envelope`, or both comma-separated
      # @param signer_access_code [String] optional signer credential; nil or blank raises when supplied
      # @see GET /documents/{document_id}
      # @example Fetch a document
      #   # Request: GET /documents/{document_id}
      #   client.documents.details('document-id')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'resource' => 'document',
      #     'id' => 'document-id',
      #     'account_id' => 'account-id',
      #     'template_id' => nil,
      #     'name' => 'customer_agreement.pdf',
      #     'status' => 'metadata_ready',
      #     'artifacts' => {
      #       'original' => 'https://api.assinafy.com.br/v1/documents/1032009d.../download/original',
      #       'thumbnail' => 'https://api.assinafy.com.br/v1/documents/1032009d.../thumbnail'
      #     },
      #     'is_closed' => false,
      #     'signing_url' => 'https://app.assinafy.com.br/sign/document-id',
      #     'decline_reason' => nil,
      #     'declined_by' => nil,
      #     'tags' => [],
      #     'assignment' => nil,
      #     'has_contract' => false,
      #     'pages' => [
      #       { 'id' => 'page-id', 'number' => 1, 'height' => 1651,
      #         'width' => 1275, 'download_url' => 'https://api.assinafy.com.br/v1/documents/.../download' }
      #     ],
      #     'created_at' => '2026-06-05T21:21:12Z',
      #     'updated_at' => '2026-06-05T21:21:15Z'
      #   }
      # @example Fetch a document as its signer without workspace credentials
      #   client.documents.details('document-id', signer_access_code: 'signer-access-code')
      def details(document_id, expand: nil, signer_access_code: WORKSPACE)
        doc_id = require_id(document_id, 'Document ID')
        expansions = expansions(expand, %w[envelope_id envelope])
        access_code = document_access_code(signer_access_code)
        raise ValidationError.new('expand requires workspace authentication') if access_code && expansions

        call('Failed to fetch document details') do
          http_get("documents/#{doc_id}", { expand: expansions, signer_access_code: access_code },
                   workspace_auth: access_code.nil?)
        end
      end

      alias get details

      # Rename a document.
      #
      # @param document_id [String]
      # @param name        [String] the new display name (at most 255 characters)
      # @return [Hash] the updated document object (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PATCH /documents/{document_id}
      # @example Rename a document
      #   # Request: PATCH /documents/{document_id}
      #   # Body: { "name": "renamed.pdf" }
      #   client.documents.rename('document-id-2', 'renamed.pdf')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'resource' => 'document',
      #     'id' => 'document-id-2',
      #     'account_id' => 'account-id',
      #     'name' => 'renamed.pdf',
      #     'status' => 'metadata_ready',
      #     'artifacts' => { 'original' => 'https://...', 'thumbnail' => 'https://...' },
      #     'is_closed' => false,
      #     'signing_url' => 'https://app.assinafy.com.br/sign/103b0253...',
      #     'tags' => [],
      #     'created_at' => '2026-07-20T15:53:37Z',
      #     'updated_at' => '2026-07-20T15:53:41Z'
      #     # ... (see #details for the full document shape)
      #   }
      def rename(document_id, name)
        doc_id   = require_id(document_id, 'Document ID')
        new_name = require_string(name, 'Name', max_length: 255)

        call('Failed to rename document') do
          http_patch("documents/#{doc_id}", body_params(name: new_name))
        end
      end

      # Poll {#details} until the document reaches a {READY_STATUSES ready} status,
      # raising if it reaches a {FAILED_STATUSES failed} status or the deadline elapses.
      #
      # @param document_id           [String]
      # @param max_wait_seconds      [Integer] total deadline (default: 30)
      # @param poll_interval_seconds [Integer] (default: 2)
      # @return [Hash] the document once it is ready
      # @raise [Assinafy::Error] on timeout or terminal failed status
      # @see #details
      # @example Block until a freshly uploaded document is processed
      #   # Polls GET /documents/{document_id} every 2s until status is ready.
      #   client.documents.wait_until_ready('document-id', max_wait_seconds: 30)
      #
      #   # Response (unwrapped data payload): same shape as #details, with a ready status:
      #   {
      #     'resource' => 'document',
      #     'id' => 'document-id',
      #     'status' => 'metadata_ready', # one of READY_STATUSES
      #     # ... (see #details for the full document shape)
      #   }
      def wait_until_ready(document_id, max_wait_seconds: 30, poll_interval_seconds: 2)
        doc_id = require_id(document_id, 'Document ID')
        unless [max_wait_seconds, poll_interval_seconds].all? do |value|
                 value.is_a?(Numeric) && value.real? && value.finite? && value > 0
               end
          raise ValidationError.new('Wait and poll intervals must be positive numbers')
        end

        clock    = Process::CLOCK_MONOTONIC
        deadline = Process.clock_gettime(clock) + max_wait_seconds
        attempts = 0
        last_document = nil

        @logger.info("Waiting for document to be ready: #{doc_id}")

        while Process.clock_gettime(clock) < deadline
          attempts += 1
          begin
            doc = last_document = details(doc_id)
            status = doc['status'] || 'unknown'

            @logger.debug("Document status check #{attempts}: #{status}")

            return doc if READY_STATUSES.include?(status)

            raise_processing_error!(doc_id, doc, status) if FAILED_STATUSES.include?(status)
          rescue NetworkError => e
            @logger.warn("Error checking document status: #{e.message}")
          end

          remaining = deadline - Process.clock_gettime(clock)
          break unless remaining > 0

          sleep([poll_interval_seconds, remaining].min)
        end

        raise Assinafy::Error.new(
          'Timeout waiting for document to be ready',
          { document_id: doc_id, attempts: attempts, document: last_document }
        )
      end

      # Download a document artifact as raw bytes.
      #
      # @param document_id   [String]
      # @param artifact_name [String] `original`, `certificated`, `certificate-page`, `pades`, or
      #   `bundle` (default `certificated`)
      # @param signer_access_code [String] optional signer credential; signer access permits only `original`
      # @return [String] binary PDF body
      # @raise [Assinafy::ValidationError] on an invalid ID or unknown artifact
      # @see GET /documents/{document_id}/download/{artifact_name}
      # @example Download the original upload and save it to disk
      #   # Request: GET /documents/{document_id}/download/original
      #   bytes = client.documents.download('document-id', 'original')
      #
      #   # Response: raw bytes of the PDF (NOT a JSON envelope), e.g. a 607-byte String:
      #   bytes.class      # => String
      #   bytes.bytesize   # => 607
      #   File.binwrite('original.pdf', bytes)
      # @example Download the original as its signer
      #   client.documents.download('document-id', signer_access_code: 'signer-access-code')
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      def download(document_id, artifact_name = nil, signer_access_code: WORKSPACE)
        doc_id = require_id(document_id, 'Document ID')
        access_code = document_access_code(signer_access_code)
        artifact_name ||= access_code ? 'original' : 'certificated'
        art = require_one_of(artifact_name, ARTIFACT_TYPES, 'artifact')
        if access_code && art != 'original'
          raise ValidationError.new('Signer access can download only the original artifact')
        end

        call_binary('Failed to download document') do
          http_get("documents/#{doc_id}/download/#{art}", { signer_access_code: access_code },
                   workspace_auth: access_code.nil?)
        end
      end

      # Download the document thumbnail (PNG/JPEG bytes).
      #
      # @param document_id [String]
      # @return [String] binary image body
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @param artifact [String, nil] `certificated` renders signatures and stamps; other values use the original
      # @param signer_access_code [String] optional signer credential; signed renders require workspace access
      # @note Signed renders require a certificated document and workspace credentials. Rendering can answer
      #   503 with Retry-After; the SDK does not retry. Do not cache signed renders.
      # @see GET /documents/{document_id}/thumbnail
      # @example Download the thumbnail and save it
      #   # Request: GET /documents/{document_id}/thumbnail
      #   bytes = client.documents.thumbnail('document-id')
      #
      #   # Response: raw image bytes (NOT a JSON envelope), e.g. a 4973-byte JPEG String:
      #   bytes.class               # => String
      #   bytes.byteslice(0, 4)     # => "\xFF\xD8\xFF\xE0" (JPEG magic bytes)
      #   File.binwrite('thumb.jpg', bytes)
      def thumbnail(document_id, artifact: nil, signer_access_code: WORKSPACE)
        require_string(artifact, 'Artifact') unless artifact.nil?
        doc_id = require_id(document_id, 'Document ID')
        access_code = document_access_code(signer_access_code)
        if access_code && artifact == 'certificated'
          raise ValidationError.new('Signed renders require workspace authentication')
        end

        call_binary('Failed to download document thumbnail') do
          http_get("documents/#{doc_id}/thumbnail", { artifact: artifact, signer_access_code: access_code },
                   workspace_auth: access_code.nil?)
        end
      end

      # Download a single page artifact.
      #
      # @param document_id [String]
      # @param page_id     [String]
      # @return [String] binary image body
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @param artifact [String, nil] `certificated` renders signatures and stamps; other values use the original
      # @param signer_access_code [String] optional signer credential; signed renders require workspace access
      # @note Signed renders require a certificated document and workspace credentials. Rendering can answer
      #   503 with Retry-After; the SDK does not retry. Certificate pages have no page ID.
      #   Digital-certificate seals are visible only in the pades artifact. Do not cache signed renders.
      # @see GET /documents/{document_id}/pages/{page_id}/download
      # @example Download a single page image
      #   # Request: GET /documents/{document_id}/pages/{page_id}/download
      #   bytes = client.documents.download_page('document-id',
      #                                          'page-id')
      #
      #   # Response: raw image bytes (NOT a JSON envelope):
      #   bytes.class      # => String
      #   File.binwrite('page-1.png', bytes)
      def download_page(document_id, page_id, artifact: nil, signer_access_code: WORKSPACE)
        require_string(artifact, 'Artifact') unless artifact.nil?
        doc_id = require_id(document_id, 'Document ID')
        pid    = require_id(page_id, 'Page ID')
        access_code = document_access_code(signer_access_code)
        if access_code && artifact == 'certificated'
          raise ValidationError.new('Signed renders require workspace authentication')
        end

        call_binary('Failed to download page') do
          http_get("documents/#{doc_id}/pages/#{pid}/download",
                   { artifact: artifact, signer_access_code: access_code }, workspace_auth: access_code.nil?)
        end
      end

      # Read one page of document activities as an Array. Use {#activities_page} for pagination metadata.
      #
      # @param document_id [String]
      # @return [Array<Hash>] newest-first activity entries (empty Array when there are none)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @param params [Hash] `sort` (`id` or `-id`), `page`, `per_page`
      # @see GET /documents/{documentId}/activities
      # @example List a document's activity log
      #   # Request: GET /documents/{document_id}/activities
      #   client.documents.activities('document-id')
      #
      #   # Response (unwrapped data payload):
      #   [
      #     {
      #       'id' => 8304,
      #       'event' => 'document_metadata_ready',
      #       'message' => 'Documento processado.',
      #       'payload' => [],
      #       'origin' => nil,
      #       'created_at' => '2026-06-05T21:21:15Z'
      #     },
      #     {
      #       'id' => 8303,
      #       'event' => 'document_uploaded',
      #       'message' => 'Documento criado.',
      #       'payload' => [],
      #       'origin' => { 'ip' => '192.0.2.1', 'user-agent' => 'assinafy-ruby-sdk/1.3.1' },
      #       'created_at' => '2026-06-05T21:21:13Z'
      #     }
      #   ]
      def activities(document_id, params = {})
        activities_page(document_id, params).fetch(:data)
      end

      # Read document activities together with pagination metadata (20 entries per page by default).
      #
      # @param document_id [String]
      # @param params [Hash] `sort` (`id` or `-id`), `page`, `per_page`
      # @return [Hash] `{ data: [DocumentActivity, ...], meta: { current_page:, per_page:, total:, last_page: } }`
      # @raise [Assinafy::ValidationError] on invalid document ID or query parameters
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /documents/{documentId}/activities
      # @example Read the oldest activities and their pagination headers
      #   client.documents.activities_page('document-id', sort: 'id', page: 1, per_page: 20)
      #   # Request: GET /documents/document-id/activities?sort=id&page=1&per-page=20 (no body)
      #   # => { data: [{ 'id' => 1, 'event' => 'document_uploaded', 'message' => 'Document created.',
      #   #               'payload' => [], 'origin' => nil, 'created_at' => '2026-11-04T12:00:00Z' }],
      #   #      meta: { current_page: 1, per_page: 20, total: 1, last_page: 1 } }
      def activities_page(document_id, params = {})
        doc_id = require_id(document_id, 'Document ID')
        query = activity_params(params)
        call_list('Failed to fetch document activities') do
          http_get("documents/#{doc_id}/activities", query)
        end
      end

      # Read the announced hiding date and exemption for a document. Requires an owner on an eligible plan.
      # @param document_id [String] document ID
      # @return [Hash] deletes_on (date or nil) and kept (boolean)
      # @raise [Assinafy::ValidationError] on an invalid document ID
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see GET /documents/{documentId}/retention
      # @example Read a scheduled hiding (no body)
      #   client.documents.retention('doc') # => { 'deletes_on' => '2027-01-08', 'kept' => false }
      def retention(document_id)
        path = "documents/#{require_id(document_id, 'Document ID')}/retention"
        call('Failed to fetch document retention') { http_get(path) }
      end

      # Permanently exempt a document from retention and cancel any announced hiding. Idempotent.
      # @param document_id [String] document ID
      # @return [Hash] updated document retention status
      # @raise [Assinafy::ValidationError] on an invalid document ID
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see PUT /documents/{documentId}/retention/keep
      # @example Keep a document (no body)
      #   client.documents.keep('doc') # => { 'deletes_on' => nil, 'kept' => true }
      def keep(document_id)
        path = "documents/#{require_id(document_id, 'Document ID')}/retention/keep"
        call('Failed to keep document') { http_put(path) }
      end

      # Delete a document from the workspace. Only allowed for "deletable" statuses. A document in
      # `pending_signature` or `pending_identity_review` is cancelled first, exactly as {#cancel} does;
      # use {#cancel} to stop signing and keep the document.
      # @param unassigned_only [Boolean] true prevents cancelling an assignment, even during concurrent creation
      # @example DELETE /documents/doc?unassigned_only=true with no body
      #   client.documents.delete('doc', unassigned_only: true) # => nil, or 409 DocumentAssigned
      #
      # @param document_id [String]
      # @return [nil]
      # @raise [Assinafy::ApiError] on an unsuccessful API response: `409` (`EnvelopeOpen`) for a document
      #   of an open envelope, `400` for a certificated document or one still being processed
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see DELETE /documents/{documentId}
      # @example Delete a deletable document
      #   # Request: DELETE /documents/{document_id}
      #   client.documents.delete('document-id')
      #
      #   # Response: the API returns { "status": 200, "data": [] }; the SDK returns nil.
      #   # => nil
      def delete(document_id, unassigned_only: false)
        doc_id = require_id(document_id, 'Document ID')

        require_boolean(unassigned_only, 'unassigned_only')
        call_void('Failed to delete document') do
          http_delete("documents/#{doc_id}", unassigned_only ? { unassigned_only: true } : {})
        end
      end

      # Cancel a document that is `pending_signature` or `pending_identity_review` and keep it.
      # It moves to `rejected_by_user`; its signers and owner are notified and its files and history stay.
      # A fully signed document answers `409` (`DocumentClosed`). A document of an open envelope answers
      # `409` (`EnvelopeOpen`): cancel the envelope or remove the document from it instead.
      #
      # @param document_id [String]
      # @return [Hash] the cancelled Document
      # @raise [Assinafy::ApiError] on an unsuccessful API response (`400` when not cancellable)
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on an invalid ID
      # @see PUT /documents/{documentId}/cancel
      # @example Cancel signing and keep the document
      #   client.documents.cancel('document-id') # PUT; no body
      #   # => { 'resource' => 'document', 'id' => 'document-id', 'status' => 'rejected_by_user',
      #   #      'is_closed' => true, 'name' => 'contract.pdf', ... }
      def cancel(document_id)
        doc_id = require_id(document_id, 'Document ID')

        call('Failed to cancel document') { http_put("documents/#{doc_id}/cancel") }
      end

      # Move a document to a team. A document of an envelope answers 400: use `envelopes.set_team`.
      # @param document_id [String] document ID
      # @param team_id [String, nil] destination team, or nil for the whole workspace (owner only)
      # @return [Hash] updated document
      # @raise [ValidationError] for invalid IDs
      # @raise [ApiError, NetworkError] on request failure
      # @see PUT /documents/{documentId}/team
      # @example Body {"team_id":"legal"}
      #   client.documents.set_team('doc', 'legal')
      #   # => { 'id' => 'doc', 'team_id' => 'legal', 'name' => 'agreement.pdf' }
      def set_team(document_id, team_id)
        move_to_team("documents/#{require_id(document_id, 'Document ID')}/team", team_id)
      end

      # Create a document from a template; its assignment is created asynchronously.
      # Poll until pending_signature or failed. Placed signer fields use collect; DigitalCertificate
      # requires a template without those fields. Editor roles are filled through editor_fields.
      # The server validates signing-step relationships using the template's role types; copy receivers
      # do not participate in signing steps.
      #
      # @param template_id          [String]
      # @param signers_or_payload   [Array<Hash>, Hash] signer references (`role_id` + `id`, or `email` and
      #   `name`) or a full payload Hash. When a Hash is passed, `options` is merged into it. Several contacts
      #   can sign in one role, with an entry each.
      # @param options              [Hash] additional body fields (`name`, `message`,
      #   `editor_fields`, `expires_at`, `max_total_credits`, ...)
      # @option options [Array<String>] :tags up to 1000 tag names to merge with the template defaults
      # @option options [String, Integer, nil] :expires_at ISO 8601 date/time or Unix seconds
      # @option options [String] :team_id file the generated document under this team
      # @option options [Array<Hash>] :editor_fields `field_id` and `value` (text, a number or true) for
      #   every field on the Editor role
      # @option options [Boolean] :require_signature_image require a signature image for virtual signing
      # @option options [Boolean] :hide_signers keep the signers from seeing each other (paid plans)
      # @option options [Boolean] :hide_signer_count also withhold how many signers there are
      # @option options [String] :idempotency_key sent as Idempotency-Key, never in the JSON body;
      #   also accepted in a full payload Hash, with options taking precedence
      # @param account_id_override  [String, nil]
      # @return [Hash] uploaded document with assignment: nil until background processing finishes
      #
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /accounts/{account_id}/templates/{template_id}/documents
      # @example Create a document from a template with two signers
      #   # Request: POST /accounts/{account_id}/templates/{template_id}/documents
      #   # Body: {
      #   #   "name": "sample-contract.pdf",
      #   #   "message": "Message to the signers",
      #   #   "signers": [
      #   #     { "role_id": "role-id", "id": "signer-id", "verification_method": "Email",
      #   #       "notification_methods": ["Email"], "step": 1 }
      #   #   ],
      #   #   "expires_at": "2099-12-31T23:59:00Z"
      #   # }
      #   client.documents.create_from_template(
      #     'template-id',
      #     [{ role_id: 'role-id', id: 'signer-id', verification_method: 'Email',
      #        notification_methods: ['Email'], step: 1 }],
      #     name: 'sample-contract.pdf', message: 'Message to the signers', expires_at: '2099-12-31T23:59:00Z'
      #   )
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'resource' => 'document',
      #     'id' => 'document-id-4',
      #     'account_id' => '1a',
      #     'template_id' => 'template-id',
      #     'name' => 'sample-contract.pdf',
      #     'status' => 'uploaded',
      #     'assignment' => nil,
      #     'tags' => [{ 'id' => 'ab12cd34...', 'name' => 'Onboarding' }],
      #     'created_at' => '2024-07-23T15:05:17Z',
      #     'updated_at' => '2024-07-23T15:05:17Z'
      #     # ... (artifacts, pages, is_closed, decline_reason; see docs for full shape)
      #   }
      def create_from_template(template_id, signers_or_payload, options = {}, account_id_override = nil)
        tmpl_id = require_id(template_id, 'Template ID')
        acc_id  = account_id(account_id_override)
        options = require_payload(options, 'Template document options').transform_keys(&:to_s)
        body    = template_body(signers_or_payload, options, require_signer_id: true)
        require_string(body['name'], 'Document name', max_length: 255) if body.key?('name')
        require_id(body['team_id'], 'Team ID') if body.key?('team_id')
        tag_names(body['tags'], allow_empty: true) if body.key?('tags')
        headers = idempotency_headers(body.delete('idempotency_key'))

        @logger.info("Creating document from template #{tmpl_id} for account #{acc_id}")

        call('Failed to create document from template') do
          http_post("accounts/#{acc_id}/templates/#{tmpl_id}/documents", body, headers: headers)
        end
      end

      # Estimate the cost of creating a document from a template without consuming credits.
      #
      # @param template_id          [String]
      # @param signers_or_payload   [Array<Hash>, Hash] signers with required +role_id+ and
      #   optional +verification_method+, +notification_methods+, +sign_as+, +step+ and +embedded+. A full
      #   payload may include +require_signature_image+, +hide_signers+ and +hide_signer_count+, which do not
      #   affect cost. Signer IDs are optional
      # @param account_id_override  [String, nil]
      # @return [Hash] cost breakdown with current account balances
      #
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /accounts/{account_id}/templates/{template_id}/documents/estimate-cost
      # @example Estimate cost before creating from a template
      #   # Request: POST /accounts/{account_id}/templates/{template_id}/documents/estimate-cost
      #   # Body: { "signers": [{ "role_id": "fa8c14f3...", "notification_methods": ["Email"] }] }
      #   client.documents.estimate_cost_from_template(
      #     'template-id',
      #     [{ role_id: 'fa8c14f3...', notification_methods: ['Email'] }]
      #   )
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'documents' => 1,
      #     'credits' => 0,
      #     'needs_extra_document' => false,
      #     'extra_document_cost' => 0,
      #     'total_credits' => 0,
      #     'breakdown' => [], # [{ 'code'=>'NotificationWhatsapp', 'cost'=>0.45, 'quantity'=>1, ... }]
      #     'document_balance' => 62,
      #     'credit_balance' => 0,
      #     'has_sufficient_resources' => true,
      #     'blocking_reason' => nil, # e.g. 'PendingPayment' / 'InsufficientDocuments' when blocked
      #     'message' => nil
      #   }
      def estimate_cost_from_template(template_id, signers_or_payload, account_id_override = nil)
        tmpl_id = require_id(template_id, 'Template ID')
        acc_id  = account_id(account_id_override)
        body = template_body(signers_or_payload).slice('signers', *TEMPLATE_OPTIONS)
        body['signers'].map! do |signer|
          signer.slice('role_id', 'verification_method', 'notification_methods', 'sign_as', 'step', 'embedded')
        end

        call('Failed to estimate cost from template') do
          http_post("accounts/#{acc_id}/templates/#{tmpl_id}/documents/estimate-cost", body)
        end
      end

      # Verify a certificated document by its signature hash or its verification code.
      #
      # @param hash [String] the signature hash, or the document's verification code
      # @return [Hash] verification result; `is_valid` is false when the hash is unknown. `signer_count` and
      #   `completed_count` are nil on a document sent with `hide_signer_count`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /documents/{signature_hash}/verify
      # @example Verify a certificated document
      #   # Request: GET /documents/{signature_hash}/verify
      #   client.documents.verify('FE32EDDADE7CBDDCBB934E7402047450B0E59C02')
      #
      #   # Response (unwrapped data payload) - verified:
      #   {
      #     'hash' => 'FE32EDDADE7CBDDCBB934E7402047450B0E59C02',
      #     'id' => 'activity-id',
      #     'agreement_code' => '550E8400-E29B-41D4-A716-446655440000', # printed on the certificate
      #     'status' => 'certificated',
      #     'page_count' => '1',
      #     'signer_count' => '1',
      #     'completed_count' => 1,
      #     'completed_at' => '2023-01-27T19:27:44Z',
      #     'certificated_at' => '2023-01-27T19:27:45Z',
      #     'verified_at' => '2023-01-27T19:27:46Z',
      #     'erased_at' => nil,
      #     'is_valid' => true,
      #     'message' => ''
      #   }
      #   # Not verified: { 'hash' => 'INVALIDHASHEXAMPLE', 'id' => nil, 'agreement_code' => nil,
      #   #   'status' => nil, 'is_valid' => false, 'message' => 'Document not signed or not found.', ... }
      def verify(hash)
        h = require_id(hash, 'Signature hash')

        call('Failed to verify document') do
          http_get("documents/#{h}/verify", {}, workspace_auth: false)
        end
      end

      # Fetch what anyone with the document's ID can see of it, without authentication.
      #
      # @param document_id [String]
      # @return [Hash] PublicDocument; page_count is text
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /public/documents/{document_id}
      # @example Fetch public-facing document info (no auth required)
      #   # Request: GET /public/documents/{document_id}
      #   client.documents.public_info('39adfe3r5a3a')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'resource' => 'document',
      #     'id' => 'doc1',
      #     'name' => '1.pdf',
      #     'page_count' => '1',
      #     'created_by' => 'John Smith'
      #   }
      def public_info(document_id)
        doc_id = require_id(document_id, 'Document ID')

        call('Failed to fetch public document info') do
          http_get("public/documents/#{doc_id}", {}, workspace_auth: false)
        end
      end

      # Sends the signer this document's signature request again by email, with its existing link and,
      # when the verification method uses one, its verification code; nothing is renewed. At most once
      # every two minutes per signer; an envelope's documents share that interval. Public endpoint: no
      # workspace credentials are sent.
      #
      # @param document_id [String]
      # @param recipient   [String] the signer's email address (required)
      # @param channel     [String] delivery channel; only `"email"` is accepted
      # @param email       [String, nil] earlier name for `recipient:`; sent as `recipient`
      # @return [Hash] `{ 'document' => Hash, 'channel' => String, 'recipient' => String }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] when the recipient is missing or not an email address,
      #   when the channel is not `email`, or when both `recipient:` and `email:` are given
      # @see PUT /public/documents/{document_id}/send-token
      # @example Send the signature request again (no auth required)
      #   client.documents.send_token('document-id', recipient: 'signer@example.com')
      #
      #   # Request: PUT /public/documents/{document_id}/send-token
      #   # Body: { "channel": "email", "recipient": "signer@example.com" }
      #
      #   # => {
      #   #   'document'  => { 'resource' => 'document', 'id' => 'doc1', 'name' => '1.pdf',
      #   #                    'page_count' => 1, 'created_by' => 'John Smith' },
      #   #   'channel'   => 'email',
      #   #   'recipient' => 'signer@example.com'
      #   # }
      def send_token(document_id, recipient: nil, channel: 'email', email: nil)
        doc_id = require_id(document_id, 'Document ID')
        raise ValidationError.new('Use either recipient or email, not both') if recipient && email
        raise ValidationError.new('Channel must be email') unless channel == 'email'

        address = Utils.require_email(recipient || email)

        call('Failed to send signer token') do
          http_put("public/documents/#{doc_id}/send-token", { 'channel' => 'email', 'recipient' => address },
                   workspace_auth: false)
        end
      end

      # List tags attached to a document.
      #
      # @param document_id [String]
      # @param account_id_override [String, nil]
      # @param expand [String, Array<String>, nil] in_use, documents_count, templates_count and
      #   default_for_templates_count
      # @return [Array<Hash>] the document's tag objects
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{account_id}/documents/{document_id}/tags
      # @example List the tags attached to a document
      #   # Request: GET /accounts/{account_id}/documents/{document_id}/tags
      #   client.documents.list_tags('document-id')
      #
      #   # Response (unwrapped data payload):
      #   [
      #     {
      #       'id' => 'tag-id',
      #       'name' => 'customer-agreement',
      #       'color' => 'ff8800',
      #       'created_at' => '2026-06-05T21:21:19Z',
      #       'updated_at' => '2026-06-05T21:21:19Z'
      #     }
      #   ]
      # @example Include how often each tag is used
      #   # Request: GET /accounts/{account_id}/documents/{document_id}/tags?expand=documents_count
      #   client.documents.list_tags('document-id', expand: 'documents_count')
      #   # => [{ 'id' => 'tag-id', 'name' => 'customer-agreement', 'documents_count' => 3, ... }]
      def list_tags(document_id, account_id_override = nil, expand: nil)
        acc_id = account_id(account_id_override)
        doc_id = require_id(document_id, 'Document ID')

        expansion = expansions(expand, %w[in_use documents_count templates_count default_for_templates_count])

        call_array('Failed to list document tags') do
          http_get("accounts/#{acc_id}/documents/#{doc_id}/tags", { expand: expansion })
        end
      end

      # Replace the document's full tag set. Passing an empty array detaches
      # all tags from the document.
      #
      # @param document_id [String]
      # @param tags [Array<String>] tag names, sent as given. Unknown names can create new tags.
      # @param account_id_override [String, nil]
      # @return [Array<Hash>] the document's full tag set after replacement (empty Array when detaching all)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /accounts/{account_id}/documents/{document_id}/tags
      # @example Replace the tag set with a single tag
      #   # Request: PUT /accounts/{account_id}/documents/{document_id}/tags
      #   # Body: { "tags": ["Contracts"] }
      #   client.documents.replace_tags('document-id', ['Contracts'])
      #
      #   # Response (unwrapped data payload):
      #   [
      #     {
      #       'id' => 'tag-id-2',
      #       'name' => 'Contracts',
      #       'color' => nil,
      #       'created_at' => '2026-05-14T12:00:00Z',
      #       'updated_at' => '2026-05-14T12:00:00Z'
      #     }
      #   ]
      #   # Passing [] detaches all tags and returns [].
      def replace_tags(document_id, tags, account_id_override = nil)
        acc_id = account_id(account_id_override)
        doc_id = require_id(document_id, 'Document ID')

        call_array('Failed to replace document tags') do
          http_put("accounts/#{acc_id}/documents/#{doc_id}/tags",
                   body_params(tags: tag_names(tags, allow_empty: true)))
        end
      end

      # Attach additional tags to a document without removing existing tags.
      #
      # @param document_id [String]
      # @param tags [Array<String>] up to 1000 tag names, sent as given. Unknown names can create new tags.
      # @param account_id_override [String, nil]
      # @return [Array<Hash>] the document's full tag set after the append
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /accounts/{account_id}/documents/{document_id}/tags
      # @example Attach a tag without removing existing ones
      #   # Request: POST /accounts/{account_id}/documents/{document_id}/tags
      #   # Body: { "tags": ["customer-agreement"] }
      #   client.documents.append_tags('document-id', ['customer-agreement'])
      #
      #   # Response (unwrapped data payload):
      #   [
      #     {
      #       'id' => 'tag-id',
      #       'name' => 'customer-agreement',
      #       'color' => 'ff8800',
      #       'created_at' => '2026-06-05T21:21:19Z',
      #       'updated_at' => '2026-06-05T21:21:19Z'
      #     }
      #   ]
      def append_tags(document_id, tags, account_id_override = nil)
        acc_id = account_id(account_id_override)
        doc_id = require_id(document_id, 'Document ID')

        call_array('Failed to append document tags') do
          http_post("accounts/#{acc_id}/documents/#{doc_id}/tags",
                    body_params(tags: tag_names(tags)))
        end
      end

      # Detach a single tag from a document. The tag itself is not deleted.
      #
      # @param document_id [String]
      # @param tag_id [String]
      # @param account_id_override [String, nil]
      # @return [Hash] `{ 'detached' => true }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see DELETE /accounts/{account_id}/documents/{document_id}/tags/{tag_id}
      # @example Detach a single tag from a document
      #   # Request: DELETE /accounts/{account_id}/documents/{document_id}/tags/{tag_id}
      #   client.documents.detach_tag('document-id', 'tag-id-3')
      #
      #   # Response (unwrapped data payload):
      #   { 'detached' => true }
      #   # Detaching a tag that was not attached is a no-op (still returns { 'detached' => true }).
      def detach_tag(document_id, tag_id, account_id_override = nil)
        acc_id = account_id(account_id_override)
        doc_id = require_id(document_id, 'Document ID')
        tid    = require_id(tag_id, 'Tag ID')

        call('Failed to detach document tag') do
          http_delete("accounts/#{acc_id}/documents/#{doc_id}/tags/#{tid}")
        end
      end

      # Convenience: true when the document is `certificated`, or when the
      # embedded assignment summary reports all signers complete.
      #
      # @param document_id [String]
      # @return [Boolean]
      # @raise [ValidationError] on an invalid document ID
      # @raise [ApiError, NetworkError] on request failure
      # @see #details
      # @example Check whether every signer has completed
      #   # Fetches GET /documents/{document_id} and inspects status + assignment.summary.
      #   client.documents.fully_signed?('document-id')
      #
      #   # Return value (computed locally from the document, not a server payload):
      #   # => false  (true when status == 'certificated', or every signer in
      #   #            assignment.summary is completed)
      def fully_signed?(document_id)
        doc = details(document_id)
        return true if doc['status'] == 'certificated'

        summary = doc.dig('assignment', 'summary')
        if summary && summary['signer_count'].is_a?(Integer)
          summary['signer_count'] > 0 && summary['signer_count'] == summary['completed_count']
        else
          false
        end
      end

      # Convenience: derive a {signed, total, pending, percentage} progress
      # Hash from the document's assignment summary.
      #
      # @param document_id [String]
      # @return [Hash{Symbol=>Integer,Float}]
      # @raise [ValidationError] on an invalid document ID
      # @raise [ApiError, NetworkError] on request failure
      # @see #details
      # @example Derive signing progress from the document's assignment summary
      #   # Fetches GET /documents/{document_id} and reduces assignment.summary locally.
      #   client.documents.signing_progress('document-id')
      #
      #   # Return value (computed locally; percentage is signed/total rounded to 2 decimals):
      #   { signed: 0, total: 0, pending: 0, percentage: 0.0 }
      def signing_progress(document_id)
        doc     = details(document_id)
        summary = doc.dig('assignment', 'summary')
        signers = doc.dig('assignment', 'signers') || []

        total      = (summary && summary['signer_count']) || signers.length
        signed     = (summary && summary['completed_count']) || 0
        pending    = [total - signed, 0].max
        percentage = total > 0 ? (signed.to_f / total * 10_000).round / 100.0 : 0.0

        { signed: signed, total: total, pending: pending, percentage: percentage }
      end

      # Read the sender's stated signing capacities. Requires documents:read.
      # @param document_id [String]
      # @return [Array<Hash>] signer_id and sign_as, or [] before assignment creation
      # @raise [ValidationError] on an invalid ID
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see GET /documents/{documentId}/signer-capacities
      # @example
      #   client.documents.signer_capacities('document-id') # GET; no body
      #   # => [{ 'signer_id' => 'signer-id', 'sign_as' => 'Witness' }]
      def signer_capacities(document_id)
        id = require_id(document_id, 'Document ID')
        call_array('Failed to read signer capacities') { http_get("documents/#{id}/signer-capacities") }
      end

      # Read invitation delivery/open timestamps. Opens are hints, not proof a person read the message.
      # Requires documents:read.
      # @param document_id [String]
      # @return [Array<Hash>] signer_id and notification_history, or [] before assignment creation
      # @raise [ValidationError] on an invalid ID
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see GET /documents/{documentId}/notification-history
      # @example
      #   client.documents.notification_history('document-id') # GET; no body
      #   # => [{ 'signer_id' => 'signer-id', 'notification_history' => [{ 'event' => 'signature_request',
      #   #      'status' => 'sent', 'error_code' => nil, 'error_message' => nil, 'failed_at' => nil,
      #   #      'sent_at' => '2026-12-01T12:00:00Z', 'delivered_at' => nil, 'opened_at' => nil }] }]
      def notification_history(document_id)
        id = require_id(document_id, 'Document ID')
        call_array('Failed to read notification history') { http_get("documents/#{id}/notification-history") }
      end

      # Read contacts following this document without signing. Requires documents:read.
      # @param document_id [String]
      # @return [Array<Hash>] Signer objects, in configured order, excluding deleted contacts
      # @raise [ValidationError] on an invalid ID
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see GET /documents/{documentId}/watchers
      # @example
      #   client.documents.watchers('document-id') # GET; no body
      #   # => [{ 'id' => 'contact-id', 'full_name' => 'Example Watcher', 'email' => 'watcher@example.com',
      #   #      'whatsapp_phone_number' => nil, 'government_id' => nil, 'has_accepted_terms' => false }]
      def watchers(document_id)
        id = require_id(document_id, 'Document ID')
        call_array('Failed to read document watchers') { http_get("documents/#{id}/watchers") }
      end

      # Replace watchers before a document ends. They receive a completion/decline/expiry email without a file/link.
      # Requires documents:write. Workspace notification policy does not suppress these emails.
      # @param document_id [String]
      # @param watcher_ids [Array<String>] at most ten workspace contact IDs with email; [] clears all
      # @return [Array<Hash>] Signer objects, as returned by watchers
      # @raise [ValidationError] on invalid IDs or list shape
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see PUT /documents/{documentId}/watchers
      # @example
      #   client.documents.set_watchers('document-id', ['contact-id'])
      #   # PUT body: { "watcher_ids": ["contact-id"] }
      #   # => [{ 'id' => 'contact-id', 'full_name' => 'Example Watcher', 'email' => 'watcher@example.com',
      #   #      'whatsapp_phone_number' => nil, 'government_id' => nil, 'has_accepted_terms' => false }]
      def set_watchers(document_id, watcher_ids)
        id = require_id(document_id, 'Document ID')
        unless watcher_ids.is_a?(Array) && watcher_ids.length <= 10
          raise ValidationError.new('watcher_ids must be an Array with at most ten contacts')
        end

        watcher_ids.each { |watcher| require_id(watcher, 'Watcher ID') }
        call_array('Failed to set document watchers') do
          http_put("documents/#{id}/watchers", { 'watcher_ids' => watcher_ids })
        end
      end

      private

      def document_access_code(signer_access_code)
        signer_access_code.equal?(WORKSPACE) ? nil : require_signer_access_code(signer_access_code)
      end

      def activity_params(params)
        query = query_params(require_payload(params, 'Activity parameters'))
        require_one_of(query['sort'], %w[id -id], 'Activity sort') if query.key?('sort')
        %w[page per-page].each { |key| require_integer(query[key], key, 1) if query.key?(key) }
        query
      end

      def uploaded_document_id(document)
        id = document['id'] if document.is_a?(Hash)
        return id if path_segment?(id)

        raise Assinafy::Error.new(
          'Upload succeeded but no usable document ID was returned',
          { document: document }
        )
      end

      def raise_processing_error!(document_id, document, status)
        raise Assinafy::Error.new(
          "Document processing failed with status: #{status}",
          { document_id: document_id, document: document }
        )
      end

      def template_body(signers_or_payload, options = {}, require_signer_id: false)
        body =
          if signers_or_payload.is_a?(Hash)
            signers_or_payload.merge(options)
          else
            options.merge(signers: signers_or_payload)
          end

        body = body_params(body)
        validate_template_signers!(body['signers'], require_signer_id)
        Utils.require_expiration(body['expires_at'])
        normalised = AssignmentResource.build_payload(
          body.slice('signers', 'message', 'max_total_credits', *TEMPLATE_OPTIONS),
          allow_signers_without_id: true, validate_steps: false
        )
        body['signers'].zip(normalised['signers']).each { |signer, ref| signer.merge!(ref) }
        validate_editor_fields!(body['editor_fields']) if body.key?('editor_fields')
        body
      end

      def validate_template_signers!(signers, require_signer_id)
        require_array(signers, 'Signers').each do |signer|
          require_payload(signer, 'Signer')
          require_id(signer['role_id'], 'Template role ID')
          if signer.key?('id')
            require_id(signer['id'], 'Signer ID')
          elsif require_signer_id
            Utils.require_email(signer['email'])
            require_string(signer['name'], 'Signer name')
            require_string(signer['whatsapp_phone_number'], 'WhatsApp number') if signer.key?('whatsapp_phone_number')
          end
        end
        # A signer may also be the copy receiver, and only the server knows which role is which.
        bindings = signers.select { |signer| signer['id'] }.map { |signer| signer.values_at('role_id', 'id') }
        raise ValidationError.new('A template role must have distinct signer IDs') unless bindings.uniq == bindings
      end

      def validate_editor_fields!(fields)
        raise ValidationError.new('editor_fields must be an Array') unless fields.is_a?(Array)

        fields.each do |field|
          require_payload(field, 'Editor field')
          require_id(field['field_id'], 'Editor field ID')
          value = field['value']
          next if value == true || (value.is_a?(Numeric) && value.real? && value.finite?)

          require_string(value, 'Editor field value')
        end
      end

      def tag_names(tags, allow_empty: false)
        unless tags.is_a?(Array)
          raise ValidationError.new('Tags must be an Array')
        end

        if tags.empty? && !allow_empty
          raise ValidationError.new('Tags must be a non-empty Array')
        end

        raise ValidationError.new('A request takes at most 1000 tags') if tags.length > 1000

        tags.each { |tag| require_tag_name(tag) }
      end
    end
  end
end
