# frozen_string_literal: true

module Assinafy
  # Top-level entry point for the Assinafy Ruby SDK.
  #
  # A Client owns a single Faraday connection (with shared auth headers,
  # timeouts, and User-Agent) and exposes one resource accessor per
  # documented API surface.
  #
  # @example Construct from positional args
  #   client = Assinafy::Client.create(ENV['ASSINAFY_API_KEY'], ENV['ASSINAFY_ACCOUNT_ID'])
  #
  # @example Construct from a config Hash (e.g. parsed YAML/JSON)
  #   client = Assinafy::Client.from_hash(api_key: '...', account_id: '...')
  #
  # @example Act as a user through OAuth 2.1
  #   tokens = Assinafy::Client.new.oauth.exchange_code(
  #     code: params.fetch('code'), client_id: client_id,
  #     code_verifier: verifier, redirect_uri: callback_url
  #   )
  #   client = Assinafy::Client.new(token: tokens.fetch('access_token'), account_id: '...')
  #
  # @see Assinafy::OAuth
  # @see https://api.assinafy.com.br/v1/docs
  class Client
    # @return [Resources::OAuthResource]
    attr_reader :oauth
    # @return [Resources::AccountResource]
    attr_reader :accounts
    # @return [Resources::TeamResource]
    attr_reader :teams
    # @return [Resources::UserResource]
    attr_reader :users
    # @return [Resources::DocumentResource]
    attr_reader :documents
    # @return [Resources::ContractResource]
    attr_reader :contracts
    # @return [Resources::SignerResource]
    attr_reader :signers
    # @return [Resources::SignerDocumentResource]
    attr_reader :signer_documents
    # @return [Resources::AssignmentResource]
    attr_reader :assignments
    # @return [Resources::EnvelopeResource]
    attr_reader :envelopes
    # @return [Resources::ScheduledSendResource]
    attr_reader :scheduled_sends
    # @return [Resources::WebhookResource]
    attr_reader :webhooks
    # @return [Resources::TemplateResource]
    attr_reader :templates
    # @return [Resources::FieldResource]
    attr_reader :fields
    # @return [Resources::TagResource]
    attr_reader :tags
    # @return [Support::WebhookVerifier]
    attr_reader :webhook_verifier

    ASSIGNMENT_SIGNER_KEYS = %w[verification_method notification_methods step sign_as embedded].freeze
    private_constant :ASSIGNMENT_SIGNER_KEYS

    # @param api_key        [String, nil] sent as `X-Api-Key`
    # @param token          [String, nil] OAuth access token from
    #   {Resources::OAuthResource#exchange_code}; sent as
    #   `Authorization: Bearer ...` when no `api_key` is given
    # @param account_id     [String, nil] default workspace ID for account-scoped
    #   resources; those methods document their supported per-call overrides
    # @param base_url       [String]
    # @param webhook_secret [String, nil] secret for {Support::WebhookVerifier}
    # @param timeout        [Integer] Faraday read/open timeout in seconds; keep it above 30, because a
    #   certificated page or thumbnail render can hold the response that long before answering 503
    # @param logger         [Logger, nil] receives info-level lifecycle messages
    #
    # @example Build a client and reach a resource accessor (no network call)
    #   client = Assinafy::Client.new(api_key: 'example_api_key', account_id: 'account_example')
    #   client.documents #=> #<Assinafy::Resources::DocumentResource ...>
    def initialize(api_key: nil, token: nil, account_id: nil,
                   base_url: Configuration::DEFAULT_BASE_URL,
                   webhook_secret: nil,
                   timeout: Configuration::DEFAULT_TIMEOUT,
                   logger: nil)
      config = Configuration.new(
        api_key: api_key, token: token, account_id: account_id,
        base_url: base_url, webhook_secret: webhook_secret,
        timeout: timeout, logger: logger
      )

      @connection = build_connection(config)
      @logger     = config.logger || NullLogger.new

      @oauth            = Resources::OAuthResource.new(@connection, nil, @logger)
      @accounts         = Resources::AccountResource.new(@connection, account_id, @logger)
      @teams            = Resources::TeamResource.new(@connection, account_id, @logger)
      @users            = Resources::UserResource.new(@connection, nil, @logger)
      @documents        = Resources::DocumentResource.new(@connection, account_id, @logger)
      @contracts        = Resources::ContractResource.new(@connection, account_id, @logger)
      @signers          = Resources::SignerResource.new(@connection, account_id, @logger)
      @signer_documents = Resources::SignerDocumentResource.new(@connection, nil, @logger)
      @assignments      = Resources::AssignmentResource.new(@connection, account_id, @logger)
      @envelopes        = Resources::EnvelopeResource.new(@connection, account_id, @logger)
      @scheduled_sends  = Resources::ScheduledSendResource.new(@connection, account_id, @logger)
      @webhooks         = Resources::WebhookResource.new(@connection, account_id, @logger)
      @templates        = Resources::TemplateResource.new(@connection, account_id, @logger)
      @fields           = Resources::FieldResource.new(@connection, account_id, @logger)
      @tags             = Resources::TagResource.new(@connection, account_id, @logger)
      @webhook_verifier = Support::WebhookVerifier.new(webhook_secret)
    end

    # Convenience constructor with positional `api_key`/`account_id`.
    #
    # @param api_key    [String]
    # @param account_id [String]
    # @param options    [Hash] forwarded to {#initialize}
    # @return [Client]
    #
    # @example Construct with positional credentials and an optional webhook secret
    #   client = Assinafy::Client.create('example_api_key', 'account_example', webhook_secret: 'gateway_secret')
    #   client #=> #<Assinafy::Client ...>
    def self.create(api_key, account_id, **options)
      new(api_key: api_key, account_id: account_id, **options)
    end

    # Build a Client from a Hash (string or symbol keys).
    # Useful for credentials loaded from YAML/JSON.
    #
    # @param config [Hash]
    # @return [Client]
    #
    # @example Build from a credentials Hash loaded from YAML/JSON (string or symbol keys both work)
    #   creds  = YAML.load_file('config/assinafy.yml') # { 'api_key' => '...', 'account_id' => '...' }
    #   client = Assinafy::Client.from_hash(creds)
    #   client #=> #<Assinafy::Client ...>
    def self.from_hash(config)
      cfg = Configuration.from_hash(config)
      new(
        api_key:        cfg.api_key,
        token:          cfg.token,
        account_id:     cfg.account_id,
        base_url:       cfg.base_url,
        webhook_secret: cfg.webhook_secret,
        timeout:        cfg.timeout,
        logger:         cfg.logger
      )
    end

    class << self
      # Same as {.from_hash}.
      #
      # @param config [Hash]
      # @return [Client]
      #
      # @example Build from a symbol-keyed Hash
      #   client = Assinafy::Client.from_config(api_key: 'example_api_key', account_id: 'account_example')
      #   client #=> #<Assinafy::Client ...>
      alias from_config from_hash
    end

    # High-level helper that bundles the most common workflow:
    # upload PDF → (optionally wait for metadata) → create signers → create a
    # virtual assignment for them.
    #
    # Each signer Hash carries the contact fields of {Resources::SignerResource#create} and may also
    # carry the assignment's per-signer keys: `verification_method`, `notification_methods`, `step`,
    # `sign_as` and `embedded`. The contact fields create the signer; the assignment keys go on the
    # assignment. Everything is validated before the upload, including that each signer has the
    # government_id required for certificate or biometric verification and the contact for each notification:
    # `email` for Email (the default), `whatsapp_phone_number` for Whatsapp.
    #
    # @param source         [String, Hash]   see {Resources::DocumentResource#upload}
    # @param signers        [Array<Hash>]    contact fields plus optional per-signer assignment keys
    # @param message        [String, nil]
    # @param wait_for_ready [Boolean]        poll until the document is metadata-ready (default true)
    # @param expires_at     [String, Integer, nil] ISO 8601 date, timestamp or Unix seconds
    # @param copy_receivers [Array<String>, nil] signer IDs that only receive copies
    # @param require_signature_image [Boolean, nil] require a stored signature image for virtual signing
    # @param require_scroll_to_end [Boolean, nil] require a scroll declaration before signing
    # @param approvers [Array<Hash>, nil] workspace contacts who must approve before signing starts
    # @param allow_handoff [Boolean, nil] permit a verified signer to transfer the request once
    # @param hide_signers [Boolean, nil] keep the signers from seeing each other (paid plans)
    # @param hide_signer_count [Boolean, nil] also withhold how many signers there are; requires hide_signers
    # @param reminder       [String, nil] automatic email reminders: `daily` or `weekly`
    # @param team_id        [String, nil]    file the upload under this team
    # @param account_id     [String, nil]    override the client default
    # @param max_total_credits [Numeric, String, nil] refuse the assignment when it would cost more credits
    # @return [Hash{Symbol=>Object}] `{ document: {Hash}, assignment: {Hash}, signer_ids: [String, ...] }`
    #   where `document` is the (unwrapped) document payload, `assignment` is the (unwrapped) virtual
    #   assignment, and `signer_ids` lists the IDs of the signers created during the workflow.
    # @raise [Assinafy::ValidationError] on invalid input, before anything is uploaded or created
    # @raise [Assinafy::ApiError] on an unsuccessful API response
    # @raise [Assinafy::NetworkError] on transport or TLS failure
    # @note This helper is not transactional. If a later API call fails, an uploaded
    #   document or newly created signer may remain and should be cleaned up by the caller.
    #   After an upload succeeds, SDK errors include the latest `document` and the
    #   successfully created `signer_ids` in {Error#context} for recovery.
    #
    # @example Upload a PDF and request a virtual signature from one signer
    #   result = client.upload_and_request_signatures(
    #     source:  '/path/to/contract.pdf',
    #     signers: [{ full_name: 'Example Signer', email: 'signer@example.com' }],
    #     message: 'Please review and sign'
    #   )
    #
    #   # Under the hood the SDK uploads the file, then POSTs this JSON body to
    #   # POST /documents/{document_id}/assignments (nil optional fields are dropped):
    #   #   {
    #   #     "method": "virtual",
    #   #     "signers": [{ "id": "signer-id" }],
    #   #     "message": "Please review and sign"
    #   #   }
    #
    #   # Returned (unwrapped) Hash:
    #   result
    #   #=> {
    #   #     document: {
    #   #       "resource" => "document", "id" => "document-id",
    #   #       "account_id" => "account_example", "name" => "contract.pdf",
    #   #       "status" => "metadata_ready",
    #   #       "artifacts" => { "original" => "https://.../download/original", "thumbnail" => "https://..." },
    #   #       "tags" => [], "pages" => [{ "id" => "...", "number" => 1, "height" => 1651, "width" => 1275 }]
    #   #       # ... (see docs for full shape)
    #   #     },
    #   #     assignment: {
    #   #       "resource" => "assignment", "id" => "assignment-id",
    #   #       "document_id" => "document-id", "created_at" => "2026-06-05T21:21:19Z",
    #   #       "sender_email" => "sender@example.com", "method" => "virtual",
    #   #       "expires_at" => nil, "message" => "Please review and sign",
    #   #       "signers" => [{ "id" => "signer-id", "full_name" => "Example Signer",
    #   #                       "email" => "signer@example.com", "completed" => false, "step" => 1 }],
    #   #       "copy_receivers" => [], "items" => [{ "id" => "item-id", "completed" => false }],
    #   #       "summary" => { "signer_count" => 1, "completed_count" => 0 },
    #   #       "signing_urls" => [{ "signer_id" => "signer-id", "url" => "https://.../sign/..." }]
    #   #       # ... (see docs for full shape)
    #   #     },
    #   #     signer_ids: ["signer-id"]
    #   #   }
    # @example A WhatsApp signer with a spending ceiling
    #   client.upload_and_request_signatures(
    #     source:  '/path/to/contract.pdf',
    #     signers: [{ full_name: 'Example Signer', whatsapp_phone_number: '+5511999999999',
    #                 verification_method: 'Whatsapp', notification_methods: ['Whatsapp'] }],
    #     max_total_credits: 1
    #   )
    #   # POST /accounts/{account_id}/signers body:
    #   #   { "full_name": "Example Signer", "whatsapp_phone_number": "+5511999999999" }
    #   # POST /documents/{document_id}/assignments body:
    #   #   { "method": "virtual", "max_total_credits": 1,
    #   #     "signers": [{ "id": "signer-id", "verification_method": "Whatsapp",
    #   #                   "notification_methods": ["Whatsapp"] }] }
    #   # => the same { document:, assignment:, signer_ids: } Hash as above
    def upload_and_request_signatures(source:, signers:, message: nil,
                                      wait_for_ready: true, expires_at: nil,
                                      copy_receivers: nil, reminder: nil, account_id: nil,
                                      team_id: nil, max_total_credits: nil, require_scroll_to_end: nil,
                                      require_signature_image: nil, approvers: nil, allow_handoff: nil,
                                      hide_signers: nil, hide_signer_count: nil)
      Validation.require_boolean(wait_for_ready, 'wait_for_ready')
      assignment_payload = { method: 'virtual', message: message, expires_at: expires_at,
                             copy_receivers: copy_receivers, reminder: reminder,
                             approvers: approvers, allow_handoff: allow_handoff,
                             hide_signers: hide_signers, hide_signer_count: hide_signer_count,
                             require_signature_image: require_signature_image,
                             max_total_credits: max_total_credits, require_scroll_to_end: require_scroll_to_end }
      contacts, options = preflight_workflow(signers, assignment_payload)

      @logger.info("Starting upload and signature workflow for #{signers.length} signer(s)")

      document = @documents.upload(source, { account_id: account_id, team_id: team_id }.compact)
      signer_ids = []

      begin
        document = @documents.wait_until_ready(document['id']) if wait_for_ready
        contacts.each do |contact|
          signer_ids << created_resource_id!(@signers.create(contact, account_id), 'Signer')
        end

        assignment_signers = signer_ids.zip(options).map { |id, option| { id: id, **option } }
        assignment = @assignments.create(document['id'], assignment_payload.merge(signers: assignment_signers))
        created_resource_id!(assignment, 'Assignment')

        @logger.info("Upload and signature workflow completed for document #{document['id']}")

        { document: document, assignment: assignment, signer_ids: signer_ids }
      rescue Error => e
        e.context[:document] ||= document
        e.context[:signer_ids] = signer_ids.dup
        raise
      end
    end

    # Expose the underlying Faraday connection (for advanced use cases,
    # such as adding middleware or inspecting headers in tests).
    #
    # OAuth token requests share this connection: never add middleware that
    # retries `POST /oauth/token`. A retried refresh resends a refresh token the
    # first attempt may already have retired, which ends the user's connection.
    #
    # @return [Faraday::Connection]
    #
    # @example Inspect the auth header the SDK sends
    #   client = Assinafy::Client.new(api_key: 'example_api_key', account_id: 'account_example')
    #   client.faraday_connection.headers['X-Api-Key'] #=> "example_api_key"
    def faraday_connection
      @connection
    end

    private

    def build_connection(config)
      # The API rejects TLS 1.0 and 1.1; never offer them.
      Faraday.new(url: config.base_url, ssl: { min_version: OpenSSL::SSL::TLS1_2_VERSION }) do |f|
        f.request :multipart
        f.request :json
        f.response :json, content_type: /\bjson/
        f.options.timeout      = config.timeout
        f.options.open_timeout = config.timeout
        f.headers.merge!(config.auth_headers)
        f.headers['Accept']       = 'application/json'
        f.headers['User-Agent']   = USER_AGENT
        f.adapter Faraday.default_adapter
      end
    end

    # Placeholder IDs stand in for the signers created later, so the whole
    # assignment body is validated before anything is uploaded or created.
    def preflight_workflow(signers, assignment_payload)
      unless signers.is_a?(Array) && !signers.empty? && signers.all?(Hash)
        raise ValidationError.new('Signers must be a non-empty Array of Hashes')
      end

      contacts, options = signers.map do |signer|
        option, contact = signer.partition { |key, _| ASSIGNMENT_SIGNER_KEYS.include?(key.to_s) }.map(&:to_h)
        [@signers.validate_create!(contact), option.transform_keys(&:to_sym)]
      end.transpose
      placeholders = options.each_with_index.map { |option, index| { id: "preflight-#{index}", **option } }
      preflight = Resources::AssignmentResource.build_payload(assignment_payload.merge(signers: placeholders))
      require_notification_contacts!(contacts, preflight['signers'])
      [contacts, options]
    end

    # A signer without the contact its notification uses makes the API refuse
    # the assignment only after the document and signers already exist.
    def require_notification_contacts!(contacts, assignment_signers)
      contacts.zip(assignment_signers) do |contact, signer|
        if Resources::AssignmentResource::HOSTED_VERIFICATION_METHODS.include?(signer['verification_method'])
          Validation.require_string(contact['government_id'], 'Signer government_id')
        end

        whatsapp = (signer['notification_methods']&.first || signer['verification_method']) == 'Whatsapp'
        field    = whatsapp ? 'whatsapp_phone_number' : 'email'
        next unless contact[field].to_s.strip.empty?

        raise ValidationError.new("Signer #{field} is required for #{whatsapp ? 'Whatsapp' : 'Email'} notification")
      end
    end

    def created_resource_id!(response, resource_name)
      id = response['id'] if response.is_a?(Hash)
      return id if Validation.path_segment?(id)

      raise Error.new(
        "#{resource_name} created but the API returned no usable ID",
        { response_data: response }
      )
    end
  end
end
