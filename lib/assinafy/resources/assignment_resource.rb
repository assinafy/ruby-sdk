# frozen_string_literal: true

module Assinafy
  module Resources
    # Assignments — invitations to sign a specific document. Covers virtual
    # (no positioned fields) and collect (positioned fields) methods, cost
    # estimation, signer notification resends, declines, and signing.
    #
    # See https://api.assinafy.com.br/v1/docs#assignment for the full
    # documentation of these endpoints.
    class AssignmentResource < BaseResource
      BOOLEAN_FIELDS = %i[require_scroll_to_end require_signature_image allow_handoff hide_signers
                          hide_signer_count].freeze
      OPTIONAL_FIELDS = (%i[message expires_at reminder max_total_credits approvers] + BOOLEAN_FIELDS).freeze
      METHODS           = %w[virtual collect].freeze
      REMINDERS         = %w[daily weekly].freeze
      DIGITAL_CERTIFICATE_REQUIRES_VIRTUAL = 'digital_certificate_requires_virtual'

      # How a signer's identity is verified before they may sign, set per signer
      # on the assignment. When omitted it is inferred from
      # `notification_methods`; when both are omitted, both default to `Email`.
      #
      # - `Email` — one-time code sent to the signer's email. Free.
      # - `Whatsapp` — one-time code over WhatsApp. The verification itself is
      #   not billed, but it requires the WhatsApp notification channel, which
      #   costs 0.45 credits per signer (0.4 on Pro; paid subscriptions only).
      # - `DigitalCertificate` — the signer signs with their own ICP-Brasil
      #   certificate (A1 or A3), producing a qualified PAdES signature.
      #   Requires the Digital Certificate feature, a CPF or CNPJ in the
      #   signer's `government_id`, and that the signer is alone in its signing
      #   step on a virtual assignment. Charged per certificate signer at the plan's price, on top of its
      #   notification (breakdown code `SignatureDigitalCertificate`); {#estimate_cost} returns the exact
      #   charge. A CPF requires that person's certificate (an e-CPF, or an e-CNPJ naming them as legal
      #   representative); a CNPJ requires an e-CNPJ for that company, from any
      #   of its representatives.
      # - `IdDocumentFaceMatchBasic` — government ID photos, face match and liveness.
      #   Requires its account feature and a valid CPF in `government_id`. Priced per signer by plan
      #   (Free 1.5, Standard 1, Pro 0.5, others 0.25 credits); use {#estimate_cost} for exact prices.
      VERIFICATION_METHODS = %w[Email Whatsapp DigitalCertificate IdDocumentFaceMatchBasic].freeze
      IDENTITY_REVIEW_IMAGES = %w[document_front document_back document_pdf face].freeze

      # Channels used to notify a signer of the request. Exactly one per signer;
      # WhatsApp incurs an additional cost and is available only on paid
      # subscriptions. When omitted it is inferred from `verification_method`
      # (`Whatsapp` → `["Whatsapp"]`); when both are omitted it is `["Email"]`.
      NOTIFICATION_METHODS = %w[Email Whatsapp].freeze
      SIGNER_CAPACITIES = %w[
        Sign Approve Acknowledge Party Witness Intervening Receipt IssuerEndorserGuarantor
        IssuerEndorserGuarantorSurety Surety PartySurety JointDebtor PartyJointDebtor ContractingParty
        ContractedParty Landlord Tenant Buyer Seller AttorneyInFact LegalRepresentative Employer Employee
      ].freeze

      SIGN_ITEM_KEY_MAP = {
        'item_id'  => 'itemId',
        'field_id' => 'fieldId',
        'page_id'  => 'pageId'
      }.freeze
      HOSTED_VERIFICATION_METHODS = %w[DigitalCertificate IdDocumentFaceMatchBasic].freeze

      class << self
        include Validation

        # Normalise a flexible Ruby-side assignment payload into the body
        # shape the API expects. Accepts:
        #
        # - `signers: ['id1', 'id2']` — bare IDs
        # - `signers: [{ id:, verification_method:, notification_methods:, step:, embedded:, sign_as: }]`
        # - One exact contact ID twice with distinct explicit `sign_as` values and matching settings.
        #   For collect, set `sign_as` on each of that contact's fields and place fields for both capacities.
        # - Legacy `signer_ids:`/`signerIds:` arrays of IDs
        #
        # @note Virtual requires signers. Collect uses the signers on its fields. List a signer
        #   explicitly to configure their verification, notification, step, capacity or embedding.
        # @param payload [Hash]
        # @option payload [Boolean] :require_scroll_to_end require a scroll declaration when signing
        # @option payload [Boolean] :require_signature_image require a stored signature for virtual signing
        # @option payload [Boolean] :allow_handoff allow one transfer by a verified Email or Whatsapp signer
        # @option payload [Boolean] :hide_signers keep the signers from seeing each other (paid plans);
        #   not available with a DigitalCertificate signer
        # @option payload [Boolean] :hide_signer_count also withhold how many signers there are; requires hide_signers
        # @option payload [Array<Hash>] :entries collect pages with fields. A field accepts `field_name` (up to
        #   255 characters) and `field_required` to override its definition on this document only.
        # @option payload [Array<Hash>] :approvers distinct contacts with id and optional verification_method
        #   (Email by default or Whatsapp). All must approve before the first signing step.
        # @param options [Hash]
        # @option options [Boolean] :allow_signers_without_id allow estimate-cost
        #   payloads where method-only signer descriptors carry no id
        # @option options [Boolean] :require_signers require an explicit list for scheduled sends and envelopes
        # @option options [Boolean] :validate_steps (true) false when template role metadata is needed
        #   to distinguish signers from copy receivers; it also skips the check that a DigitalCertificate
        #   signer is alone in its step or has hidden signers. Individual steps are always validated
        # @return [Hash] string-keyed body suitable for {#create} / {#estimate_cost}
        # @raise [Assinafy::ValidationError] on missing required fields
        # @example Bare signer IDs are normalised into { id: } hashes (virtual method)
        #   Assinafy::Resources::AssignmentResource.build_payload(signers: %w[s1 s2])
        #   # => { "method" => "virtual", "signers" => [{ "id" => "s1" }, { "id" => "s2" }] }
        # @example Rich signer descriptors with sequential signing steps and optional fields
        #   Assinafy::Resources::AssignmentResource.build_payload(
        #     signers:        [{ id: "s1", verification_method: "Email", notification_methods: ["Email"], step: 1 }],
        #     message:        "Please sign",
        #     expires_at:     "2099-12-31T23:59:00Z",
        #     copy_receivers: ["copy-signer-id"],
        #     reminder: "weekly"
        #   )
        #   # => {
        #   #   "method"     => "virtual",
        #   #   "signers"    => [{ "id" => "s1", "verification_method" => "Email",
        #   #                      "notification_methods" => ["Email"], "step" => 1 }],
        #   #   "message"    => "Please sign", "expires_at" => "2099-12-31T23:59:00Z",
        #   #   "copy_receiver_ids" => ["copy-signer-id"],
        #   #   "reminder" => "weekly"
        #   # }
        # @example Estimate-cost payload — method-only descriptor with no id (allow flag set)
        #   Assinafy::Resources::AssignmentResource.build_payload(
        #     { signers: [{ verification_method: "Whatsapp", notification_methods: ["Whatsapp"] }] },
        #     { allow_signers_without_id: true }
        #   )
        #   # => { "method" => "virtual", "signers" => [
        #   #      { "verification_method" => "Whatsapp", "notification_methods" => ["Whatsapp"] }
        #   #    ] }
        # @example Collect method — positioned fields include all required display settings
        #   Assinafy::Resources::AssignmentResource.build_payload(
        #     method: "collect",
        #     signers: [{ id: "signer-id" }],
        #     entries: [{
        #       page_id: "page-id",
        #       fields: [{
        #         signer_id: "signer-id",
        #         field_id: "field-id",
        #         display_settings: { left: 100, top: 100, width: 240, height: 48, fontSize: 16 }
        #       }]
        #     }]
        #   )
        #   # => {
        #   #   "method" => "collect", "signers" => [{ "id" => "signer-id" }],
        #   #   "entries" => [{ "page_id" => "page-id", "fields" => [{
        #   #     "signer_id" => "signer-id", "field_id" => "field-id",
        #   #     "display_settings" => { "left" => 100, "top" => 100, "width" => 240,
        #   #                             "height" => 48, "fontSize" => 16 }
        #   #   }] }]
        #   # }
        def build_payload(payload, options = {})
          p = Utils.clean_params(require_payload(payload, 'Assignment payload')).transform_keys(&:to_sym)

          signers = extract_signer_refs(p)
          entries = p[:entries]
          method  = p.fetch(:method, 'virtual').to_s

          validate_method!(method, signers, entries, p, options)
          validate_optional_fields!(p)

          result = { method: method }.merge(p.slice(*OPTIONAL_FIELDS))
          normalised = assignment_signers(signers, method, entries, options, p[:approvers])
          validate_hidden_signers!(p, options[:validate_steps] == false ? [] : normalised)
          result[:signers] = normalised unless normalised.empty?
          result[:copy_receiver_ids] = p.fetch(:copy_receiver_ids, p[:copy_receivers])
          result[:entries] = entries if entries
          Utils.body_params(result)
        end

        private

        def assignment_signers(signers, method, entries, options, approvers)
          normalised = signers.map { |ref| normalise_signer_ref(ref, options) }
          groups, anonymous = signer_groups(normalised, options)
          validate_certificate_method!(method, normalised)
          validate_signing_steps!(groups.values.map(&:first) + anonymous, options)
          inferred = method == 'collect' && entries ? validate_collect_entries!(entries, groups, anonymous.any?) : []
          validate_approvers!(approvers, groups.keys + inferred) unless approvers.nil?
          if inferred.any? && (options[:require_signers] || normalised.any? { |signer| signer[:step] })
            raise ValidationError.new('Every field signer must be listed when using steps, scheduling or envelopes')
          end

          # Pricing needs a descriptor even for a signer inferred from placed fields.
          normalised.concat(inferred.map { {} }) if options[:allow_signers_without_id]
          normalised
        end

        def validate_hidden_signers!(payload, signers)
          if payload[:hide_signer_count] && !payload[:hide_signers]
            raise ValidationError.new('hide_signer_count requires hide_signers: true')
          end
          return unless payload[:hide_signers]
          return if signers.none? { |signer| signer[:verification_method] == 'DigitalCertificate' }

          raise ValidationError.new('hide_signers cannot be used with a DigitalCertificate signer')
        end

        def validate_approvers!(approvers, signer_ids)
          raise ValidationError.new('approvers must be an Array') unless approvers.is_a?(Array)

          ids = approvers.map do |approver|
            ref = require_payload(approver, 'Approver').transform_keys(&:to_s)
            reject_unknown_keys!(ref, %w[id verification_method], 'approver fields')
            method = ref.fetch('verification_method', 'Email')
            require_one_of(method, NOTIFICATION_METHODS, 'Approver verification_method')
            require_id(ref['id'], 'Approver ID').downcase
          end
          return if ids.uniq == ids && !ids.intersect?(signer_ids)

          raise ValidationError.new('Approvers must be distinct from each other and from signers')
        end

        def signer_groups(signers, options)
          groups = signers.group_by { |signer| signer[:id]&.rstrip&.downcase }
          anonymous = groups.delete(nil) || []
          unless options[:validate_steps] == false
            groups.each_value { |refs| validate_capacities!(refs) if refs.length > 1 }
          end
          [groups, anonymous]
        end

        def validate_capacities!(refs)
          capacities = refs.filter_map { |ref| ref[:sign_as] }
          unless refs.length == 2 && capacities.uniq.length == 2 && refs.first[:id] == refs.last[:id]
            raise ValidationError.new('Signers must be distinct unless one ID has two explicit, distinct capacities')
          end

          settings = refs.map do |ref|
            channel = ref[:notification_methods]&.first
            method = ref[:verification_method] || channel || 'Email'
            [method, channel || (method == 'Whatsapp' ? 'Whatsapp' : 'Email'), ref[:step], ref.fetch(:embedded, false)]
          end
          return if settings.first == settings.last

          raise ValidationError.new('Both capacities must use the same methods, step and embedded setting')
        end

        def validate_method!(method, signers, entries, payload, options)
          require_one_of(method, METHODS, 'Assignment method')
          unplaced = options[:allow_signers_without_id] && entries.nil?
          if signers.empty? && (options[:require_signers] || method == 'virtual' || unplaced)
            refs = payload[:signers] || payload[:signer_ids] || payload[:signerIds]
            raise ValidationError.new('At least one signer is required', { signers: refs })
          end

          require_array(entries, 'Collect entries') if method == 'collect' && !unplaced
        end

        # Reject malformed optional fields before callers upload a document or create signers.
        def validate_optional_fields!(payload)
          require_message(payload[:message])
          BOOLEAN_FIELDS.each { |key| require_boolean(payload[key], key) if payload.key?(key) }
          Utils.require_expiration(payload[:expires_at])
          Utils.require_credit_ceiling(payload[:max_total_credits])
          require_one_of(payload[:reminder], REMINDERS, 'reminder') unless payload[:reminder].nil?

          receivers = payload.fetch(:copy_receiver_ids, payload[:copy_receivers])
          return if receivers.nil?
          return if receivers.is_a?(Array) && receivers.all? { |id| id.is_a?(String) && !id.strip.empty? }

          raise ValidationError.new('copy_receiver_ids must be an Array of signer IDs',
                                    { copy_receiver_ids: receivers })
        end

        def validate_collect_entries!(entries, groups, anonymous)
          # Method-only estimates cannot associate unnamed descriptors with individual fields.
          pairs = groups.select { |_, refs| refs.length > 1 }
          return validate_entry_overrides!(entries) if anonymous && pairs.empty?

          fields = entries.flat_map { |entry| collect_fields(entry) }.group_by { |field| field['signer_id'].downcase }
          raise ValidationError.new('Collect requires at least one field') if fields.empty?
          unless (groups.keys - fields.keys).empty?
            raise ValidationError.new('Every collect signer must own at least one field')
          end

          pairs.each { |id, refs| validate_field_capacities!(fields.fetch(id), refs) }
          anonymous ? [] : fields.keys - groups.keys
        end

        def validate_entry_overrides!(entries)
          entries.each do |entry|
            fields = Utils.body_params(require_payload(entry, 'Collect entry'))['fields']
            require_array(fields, 'Collect fields').each { |field| validate_field_overrides!(require_payload(field)) }
          end
          []
        end

        def validate_field_capacities!(fields, refs)
          capacities = fields.map { |field| field['sign_as'] }.uniq
          return if capacities.length == 2 && (refs.map { |ref| ref[:sign_as] } - capacities).empty?

          raise ValidationError.new('Each field must name a sign_as and both capacities must have fields')
        end

        def collect_fields(entry)
          page = Utils.body_params(require_payload(entry, 'Collect entry'))
          require_string(page['page_id'], 'Collect page ID')
          fields = page['fields']
          raise ValidationError.new('Collect fields must be an Array') unless fields.is_a?(Array)

          fields.each { |field| validate_collect_field!(field) }
        end

        def validate_collect_field!(field)
          require_payload(field, 'Collect field')
          require_string(field['field_id'], 'Collect field ID')
          require_id(field['signer_id'], 'Collect signer ID')
          validate_field_overrides!(field)

          display = require_payload(field['display_settings'], 'display_settings')

          total = %w[left top width height fontSize].sum do |key|
            value = display[key]
            valid = value.is_a?(Numeric) && value.real? && value.finite?
            valid &&= %w[left top].include?(key) ? value >= 0 : value > 0
            raise ValidationError.new("Invalid display_settings #{key}") unless valid

            value.to_f
          end
          raise ValidationError.new('Invalid display_settings dimensions') unless total.finite?
        end

        def validate_field_overrides!(field)
          name = field['field_name']
          unless name.nil? || (name.is_a?(String) && name.length <= 255)
            raise ValidationError.new('field_name must be a String of at most 255 characters')
          end

          require_boolean(field['field_required'], 'field_required') unless field['field_required'].nil?
        end

        def extract_signer_refs(payload)
          legacy = payload[:signer_ids] || payload[:signerIds]
          empty  = payload[:signers] == [] && legacy
          return require_array(payload[:signers], 'signers') if payload.key?(:signers) && !empty

          legacy.is_a?(Array) ? legacy : []
        end

        def normalise_signer_ref(ref, options)
          return { id: require_string(ref, 'Signer ID') } if ref.is_a?(String)
          raise ValidationError.new('Invalid signer reference', { ref: ref }) unless ref.is_a?(Hash)

          r  = ref.transform_keys(&:to_sym)
          id = r[:id] || r[:signer_id]

          normalised = { id: id }.compact.merge(signer_options(r))

          return normalised if id.is_a?(String) && !id.strip.empty?
          return normalised if id.nil? && options[:allow_signers_without_id]

          raise ValidationError.new('Invalid signer reference', { ref: ref })
        end

        def signer_options(r)
          signer = r.slice(:verification_method, :notification_methods, :step, :embedded, :sign_as).compact
          if signer.key?(:verification_method)
            require_one_of(signer[:verification_method], VERIFICATION_METHODS, 'verification_method')
          end
          require_one_of(signer[:sign_as], SIGNER_CAPACITIES, 'sign_as') if signer.key?(:sign_as)
          notification_methods!(signer[:notification_methods]) if signer.key?(:notification_methods)
          embedded_signer!(signer) if signer.key?(:embedded)
          step = signer[:step]
          unless step.nil? || (step.is_a?(Integer) && step > 0)
            raise ValidationError.new('step must be a positive Integer', { step: step })
          end

          validate_method_pair!(signer)
          signer
        end

        def notification_methods!(value)
          return if value.is_a?(Array) && value.length == 1 && NOTIFICATION_METHODS.include?(value.first)

          raise ValidationError.new(
            "notification_methods must be a non-empty Array with exactly one of: #{NOTIFICATION_METHODS.join(', ')}",
            { notification_methods: value }
          )
        end

        def embedded_signer!(ref)
          value = require_boolean(ref[:embedded], 'embedded')
          if value && HOSTED_VERIFICATION_METHODS.include?(ref[:verification_method])
            raise ValidationError.new('Embedded signing requires Email or Whatsapp verification')
          end
        end

        def validate_method_pair!(signer)
          verification = signer[:verification_method]
          notification = signer[:notification_methods]&.first
          return if verification.nil? || notification.nil? || HOSTED_VERIFICATION_METHODS.include?(verification)
          return if verification == notification

          raise ValidationError.new('notification_methods must match the verification_method')
        end

        def validate_certificate_method!(method, signers)
          return if method == 'virtual'
          return unless signers.any? { |signer| signer[:verification_method] == 'DigitalCertificate' }

          raise ValidationError.new(
            'DigitalCertificate signers require method: virtual',
            { code: DIGITAL_CERTIFICATE_REQUIRES_VIRTUAL, method: method }
          )
        end

        def validate_signing_steps!(signers, options)
          return unless options.fetch(:validate_steps, true)

          steps = signers.map { |signer| signer[:step] }
          contiguous = steps.compact.uniq.sort.each_with_index.all? { |step, index| step == index + 1 }
          if steps.any? && (steps.any?(nil) || !contiguous)
            raise ValidationError.new('Signing steps must be supplied for every signer and be contiguous from 1')
          end

          step_counts = steps.tally
          signers.each do |signer|
            next unless signer[:verification_method] == 'DigitalCertificate'
            next if step_counts[signer[:step]] == 1

            raise ValidationError.new('A DigitalCertificate signer must be alone in its signing step')
          end
        end
      end

      # List assignments for an account. API keys need accountId; OAuth tokens can infer their workspace.
      #
      # @param params [Hash] documented `sort`, `page` and `per_page` query parameters
      # @param account_id_override [String, nil]
      # @return [Hash{Symbol=>Array,Hash}] `{ data: [assignment, ...], meta: {..} }`; the `meta` key is
      #   left out, not nil, when the response carries no pagination headers
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /assignments
      # @example List assignments for the account
      #   # Request: GET /assignments?accountId={account_id}
      #   client.assignments.list
      #
      #   # Response (unwrapped data payload):
      #   {
      #     data: [
      #       {
      #         'id' => 'assignment-id',
      #         'document_id' => 'document-id',
      #         'created_at' => '2026-06-05T21:21:19Z',
      #         'sender_email' => 'sender@example.com',
      #         'method' => 'virtual',
      #         'expires_at' => nil,
      #         'message' => 'Please sign this contract',
      #         'signers' => [
      #           { 'id' => 'signer-id', 'full_name' => 'Example Signer',
      #             'email' => 'signer@example.com', 'completed' => false, 'step' => 1 }
      #         ]
      #         # ... (see docs for the full assignment shape)
      #       }
      #     ]
      #   }
      def list(params = {}, account_id_override = nil)
        acc_id = account_id_override.nil? ? @default_account_id : account_id_override
        unless acc_id.nil? && @connection.headers['Authorization'].to_s.start_with?('Bearer ')
          acc_id = account_id(acc_id)
        end
        query = require_payload(params, 'Assignment query parameters')

        call_list('Failed to list assignments') { http_get('assignments', query.merge(accountId: acc_id)) }
      end

      # Create an assignment for a document. See {.build_payload} for the
      # accepted virtual and collect payload shapes.
      #
      # @param document_id [String]
      # @param payload [Hash] assignment fields, optionally including idempotency_key
      # @param options [Hash] assignment fields as keywords
      # @option options [String] :idempotency_key reuse for the same document after a lost response.
      #   OAuth needs documents:read to retrieve the original assignment.
      # @return [Hash] the assignment object (resource, id, method, expires_at, message, signers[],
      #   items[], summary{signer_count, completed_count, signers[]}, signing_urls[], copy_receivers[])
      # @raise [Assinafy::ApiError] on an unsuccessful API response; `429` (`FreePlanEmailLimit`, with
      #   Retry-After) once a free plan reaches its daily signer email limit
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /documents/{documentId}/assignments
      # @example Create a virtual assignment for one signer
      #   resource.create("document-id", signers: %w[signer-id], message: "Please sign",
      #                   require_signature_image: true, idempotency_key: "send-1")
      #   # Idempotency-Key: send-1
      #   # Request body the SDK sends:
      #   # { "method" => "virtual", "signers" => [{ "id" => "signer-id" }],
      #   #   "require_signature_image" => true, "message" => "Please sign" }
      #   # => {
      #   #   "resource" => "assignment", "id" => "assignment-id",
      #   #   "document_id" => "document-id", "created_at" => "2026-06-05T21:21:19Z",
      #   #   "sender_email" => "sender@example.com", "method" => "virtual",
      #   #   "expires_at" => nil, "message" => "Please sign",
      #   #   "signers" => [{ "id" => "signer-id", "full_name" => "Example Signer",
      #   #     "email" => "signer@example.com", "whatsapp_phone_number" => nil,
      #   #     "has_accepted_terms" => false, "completed" => false, "notification_history" => [],
      #   #     "verification_method" => "Email", "notification_methods" => ["Email"],
      #   #     "step" => 1, "notified" => true }],
      #   #   "copy_receivers" => [],
      #   #   "items" => [{ "id" => "assignment-item-id", "page" => nil,
      #   #     "signer" => { "id" => "signer-id", ... },
      #   #     "field" => { "id" => "field-id", "name" => "Virtual",
      #   #       "type" => "virtual", "is_pre_defined" => true, ... },
      #   #     "display_settings" => [], "value" => nil, "completed" => false }],
      #   #   "summary" => { "signer_count" => 1, "completed_count" => 0, "signers" => [{ ... }] },
      #   #   "signing_urls" => [{ "signer_id" => "signer-id",
      #   #     "url" => "https://app.assinafy.com.br/sign/document-id?email=signer%40example.com" }]
      #   # } # ... (see docs for full shape)
      def create(document_id, payload = {}, **options)
        doc_id = require_id(document_id, 'Document ID')
        params, headers = creation_request(require_payload(payload).merge(options), {})
        body = self.class.build_payload(params)

        @logger.info("Creating assignment for document #{doc_id}")

        call('Failed to create assignment') { http_post("documents/#{doc_id}/assignments", body, headers: headers) }
      end

      # Schedule an assignment without creating or charging it now. Requires documents:write.
      # @param document_id [String]
      # @param payload [Hash] the same assignment payload as create, including sign_as when needed
      # @param send_at [String, Integer] from one hour to 90 days ahead; absent offset means UTC
      # @return [Hash] ScheduledSend; its deadline must be at least two hours after send_at
      # @raise [ValidationError] on invalid IDs, payload or timing
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see POST /documents/{documentId}/scheduled-sends
      # @example
      #   client.assignments.schedule('document-id', { signers: ['signer-id'] },
      #     send_at: (Time.now + 7200).iso8601)
      #   # POST body: { "method": "virtual", "signers": [{ "id": "signer-id" }],
      #   #   "send_at": "2026-12-01T12:00:00Z" }
      #   # => { 'resource' => 'scheduled_send', 'id' => 'send-id', 'type' => 'assignment',
      #   #      'document_ids' => ['document-id'], 'status' => 'pending', 'send_at' => '2026-12-01T12:00:00Z',
      #   #      'assignment_id' => nil, 'envelope_id' => nil, 'failure_reason' => nil,
      #   #      'next_attempt_at' => nil,
      #   #      'created_at' => '2026-12-01T10:00:00Z', 'processed_at' => nil }
      def schedule(document_id, payload, send_at:)
        id = require_id(document_id, 'Document ID')
        time = ScheduledSendResource.require_send_at(send_at)
        raw = require_payload(payload).transform_keys(&:to_s)
        raw['expires_at'] = ScheduledSendResource.scheduled_expiration(raw['expires_at'], time)
        body = self.class.build_payload(raw, require_signers: true).merge('send_at' => send_at)
        call('Failed to schedule assignment') { http_post("documents/#{id}/scheduled-sends", body) }
      end

      # Estimate the credit cost of a potential assignment, without creating it.
      # Accepts the same payload as {#create}, but signer descriptors may omit
      # `id`. An empty descriptor (`{}`) defaults both methods to `Email`.
      #
      # @param document_id [String]
      # @param payload     [Hash] method with signers for virtual or entries for collect
      # @return [Hash] cost breakdown (documents, credits, needs_extra_document, extra_document_cost,
      #   total_credits, breakdown[], document_balance, credit_balance, has_sufficient_resources,
      #   blocking_reason, message)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /documents/{documentId}/assignments/estimate-cost
      # @example Estimate cost of inviting a WhatsApp signer (no id needed)
      #   resource.estimate_cost("document-id",
      #                          signers: [{ verification_method: "Whatsapp" }])
      #   # Request body the SDK sends:
      #   # { "method" => "virtual", "signers" => [{ "verification_method" => "Whatsapp" }] }
      #   # => {
      #   #   "documents" => 1, "credits" => 0.45, "needs_extra_document" => false,
      #   #   "extra_document_cost" => 0, "total_credits" => 0.45,
      #   #   "breakdown" => [{ "code" => "NotificationWhatsapp", "cost" => 0.45,
      #   #                     "quantity" => 1, "unit_cost" => 0.45 }],
      #   #   "document_balance" => 62, "credit_balance" => 0,
      #   #   "has_sufficient_resources" => true, "blocking_reason" => nil, "message" => nil
      #   # }
      def estimate_cost(document_id, payload)
        doc_id = require_id(document_id, 'Document ID')
        estimate_options = { allow_signers_without_id: true }
        body = self.class.build_payload(payload, estimate_options)
                   .slice('method', 'signers', 'entries', 'approvers', 'allow_handoff', 'hide_signers',
                          'hide_signer_count')

        call('Failed to estimate assignment cost') do
          http_post("documents/#{doc_id}/assignments/estimate-cost", body)
        end
      end

      # Preview a change of recipient before sending a new invitation.
      # @param document_id [String] document with a pending participant
      # @param signer_id [String] current participant
      # @return [Hash] SignerReplacementPreview with documents, channels and credits
      # @raise [ValidationError] on invalid IDs
      # @raise [ApiError, NetworkError] on request failure, including 404 for a missing participant
      # @see GET /documents/{documentId}/signers/{signerId}/replacement
      # @example
      #   client.assignments.replacement_preview('doc', 'original') # GET, no body
      #   # => { 'documents' => [{ 'id' => 'doc', 'name' => 'contract.pdf' }],
      #   #      'channels' => ['Email'], 'credits' => 0 }
      def replacement_preview(document_id, signer_id)
        path = replacement_path(document_id, signer_id)
        call('Failed to preview signer replacement') { http_get(path) }
      end

      # Replace a pending participant while preserving fields and existing signatures.
      # @param document_id [String] document used for the preview
      # @param signer_id [String] current participant
      # @param document_ids [Array<String>] ordered pending IDs from the preview
      # @param replacement_signer_id [String] new workspace contact
      # @param reason [String] up to 255 characters
      # @param max_total_credits [Numeric, String, nil] limit on invitation charges
      # @return [Array] empty when the replacement is recorded
      # @raise [ValidationError] on invalid IDs, reason or ceiling
      # @raise [ApiError, NetworkError] on request failure, including 409 if the preview is stale
      # @see POST /documents/{documentId}/signers/{signerId}/replacement
      # @example
      #   client.assignments.replace_signer('doc', 'original', document_ids: ['doc'],
      #     replacement_signer_id: 'new', reason: 'Contact changed', max_total_credits: 0)
      #   # POST body: { "document_ids": ["doc"], "signer_id": "new", "reason": "Contact changed",
      #   #              "max_total_credits": 0 }
      #   # => []
      def replace_signer(document_id, signer_id, document_ids:, replacement_signer_id:, reason:, max_total_credits: nil)
        path = replacement_path(document_id, signer_id)
        body = body_params(document_ids:      unique_ids!(document_ids, 'document_ids'),
                           signer_id:         require_id(replacement_signer_id, 'Replacement signer ID'),
                           reason:            require_string(reason, 'Reason', max_length: 255),
                           max_total_credits: Utils.require_credit_ceiling(max_total_credits))
        call('Failed to replace signer') { http_post(path, body) }
      end

      # Update the expiration timestamp of an existing assignment. The
      # `expires_at` body field is required by the API and accepts an explicit
      # `nil` (serialized as JSON `null`) to mean "no expiration". The value is
      # therefore sent verbatim rather than through {Utils.body_params}, which
      # would drop the nil. Sending the expiration the assignment already has notifies nobody.
      #
      # @param document_id   [String]
      # @param assignment_id [String]
      # @param expires_at [String, Integer, nil] ISO 8601 date/time or Unix seconds. Nil, zero or empty text clears it.
      # @return [Hash] the updated assignment object (same shape as {#create}; expires_at reflects
      #   the new value — nil when cleared)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /documents/{documentId}/assignments/{assignmentId}/reset-expiration
      # @example Set a new expiration timestamp
      #   resource.reset_expiration("document-id", "assignment-id",
      #                             "2099-12-31T23:59:00Z")
      #   # Request body the SDK sends: { "expires_at" => "2099-12-31T23:59:00Z" }
      #   # => { "resource" => "assignment", "id" => "assignment-id",
      #   #      "method" => "virtual", "expires_at" => "2099-12-31T23:59:00Z",
      #   #      "signers" => [{ ... }], "items" => [{ ... }], "summary" => { ... },
      #   #      "signing_urls" => [{ ... }], "copy_receivers" => [] } # ... (see docs for full shape)
      # @example Clear the expiration (nil is sent verbatim as JSON null)
      #   resource.reset_expiration("document-id", "assignment-id", nil)
      #   # Request body the SDK sends: { "expires_at" => nil }
      #   # => { "resource" => "assignment", "id" => "assignment-id",
      #   #      "method" => "virtual", "expires_at" => nil, ... } # ... (see docs for full shape)
      def reset_expiration(document_id, assignment_id, expires_at)
        doc_id = require_id(document_id, 'Document ID')
        asg_id = require_id(assignment_id, 'Assignment ID')

        Utils.require_expiration(expires_at)

        call('Failed to update assignment expiration') do
          http_put("documents/#{doc_id}/assignments/#{asg_id}/reset-expiration",
                   { 'expires_at' => expires_at })
        end
      end

      # Resend the assignment notification (email/WhatsApp) to a signer.
      # May charge credits — use {#estimate_resend_cost} to preview. A signer whose identity check was
      # declined or abandoned cannot be reminded and needs a new assignment.
      #
      # @param document_id   [String]
      # @param assignment_id [String]
      # @param signer_id     [String]
      # @return [Hash] delivery confirmation (is_sent, document_id, signer_id)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/resend
      # @example Resend the signing notification to a signer
      #   resource.resend_notification("document-id", "assignment-id", "signer-id")
      #   # (no request body)
      #   # => { "is_sent" => true, "document_id" => "document-id", "signer_id" => "signer-id" }
      def resend_notification(document_id, assignment_id, signer_id)
        path = signer_path(document_id, assignment_id, signer_id)

        call('Failed to resend signer notification') { http_put("#{path}/resend") }
      end

      # Estimate the credit cost of resending the notification to a signer.
      # Does not check deadline or reminder frequency eligibility.
      #
      # @param document_id   [String]
      # @param assignment_id [String]
      # @param signer_id     [String]
      # @return [Hash] resend cost (`total`, `breakdown`, `credit_balance`, `has_sufficient_credits`)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/estimate-resend-cost
      # @example Preview the cost of resending to a WhatsApp signer
      #   resource.estimate_resend_cost("document-id", "assignment-id", "signer-id")
      #   # (no request body)
      #   # => {
      #   #   "total" => 0.45,
      #   #   "breakdown" => [{ "code" => "NotificationWhatsappResend",
      #   #                     "name" => "Whatsapp Notification Resend", "cost" => 0.45 }],
      #   #   "credit_balance" => 100,
      #   #   "has_sufficient_credits" => true
      #   # }
      def estimate_resend_cost(document_id, assignment_id, signer_id)
        path = signer_path(document_id, assignment_id, signer_id)

        call('Failed to estimate resend cost') { http_post("#{path}/estimate-resend-cost") }
      end

      # Read the account review of a signer's biometric identity verification.
      # Evidence contains summaries; images are available only while InReview.
      # The signer can sign during review, but certification awaits approval.
      #
      # @param document_id [String]
      # @param assignment_id [String]
      # @param signer_id [String]
      # @return [Hash] SignerIdentityReview; see docs/API_REFERENCE.md#signeridentityreview for all fields
      # @raise [Assinafy::ApiError] on failure, including 404 when no verification exists
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid IDs
      # @see GET /documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/identity-verification
      # @example Read an open review (no request body; workspace credentials)
      #   client.assignments.identity_review('document-id', 'assignment-id', 'signer-id')
      #   # => { 'id' => 'verification-id', 'status' => 'InReview', 'provider' => 'AssinafyVerify',
      #   #      'verification_method' => 'IdDocumentFaceMatchBasic',
      #   #      'reason_codes' => [{ 'code' => 'NAME_MISMATCH', 'description' => 'Name differs' }],
      #   #      'evidence_available' => true, 'expected' => { 'name' => 'Example Signer', 'cpf' => nil },
      #   #      'document' => { 'type' => 'CNH', 'name' => 'EXAMPLE SIGNER', 'cpf' => nil },
      #   #      'matches' => { 'cpf' => true, 'name' => 0.52, 'birth_date' => nil },
      #   #      'checks' => [{ 'name' => 'name', 'result' => 'review', 'score' => 0.52,
      #   #                     'reasons' => ['NAME_MISMATCH'] }], 'images' => ['document_front', 'face'],
      #   #      'ruleset_version' => '2026-10-12.2', 'evidence_sha256' => 'sha256-placeholder',
      #   #      'reviewed_by' => nil, 'reviewed_at' => nil, 'review_note' => nil, 'completed_at' => nil }
      def identity_review(document_id, assignment_id, signer_id)
        path = "#{signer_path(document_id, assignment_id, signer_id)}/identity-verification"

        call('Failed to fetch signer identity review') { http_get(path) }
      end

      # Download one evidence image or document PDF while a review is InReview.
      # Fetched from the provider on each call; keep the sensitive bytes out of logs and caches.
      #
      # @param document_id [String]
      # @param assignment_id [String]
      # @param signer_id [String]
      # @param name [String] document_front, document_back, document_pdf or face, as listed in the review
      # @return [String] binary JPEG, PNG or PDF bytes
      # @raise [Assinafy::ApiError] on failure; 404 after a decision or when evidence is unavailable
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid IDs or image name
      # @see GET
      #   /documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/identity-verification/images/{name}
      # @example Read the face image (no request body; workspace credentials)
      #   client.assignments.identity_review_image('document-id', 'assignment-id', 'signer-id', 'face')
      #   # => "\x89PNG\r\n\x1A\n..." # binary String
      def identity_review_image(document_id, assignment_id, signer_id, name)
        path = "#{signer_path(document_id, assignment_id, signer_id)}/identity-verification"
        require_one_of(name, IDENTITY_REVIEW_IMAGES, 'Image name')

        call_binary('Failed to download signer identity review image') { http_get("#{path}/images/#{name}") }
      end

      # Approve or reject an InReview identity verification. Rejection cancels the
      # document and notifies every signer and copy receiver. The note is recorded
      # in activities and sent to the provider; it is never shown to the signer.
      #
      # @param document_id [String]
      # @param assignment_id [String]
      # @param signer_id [String]
      # @param decision [String] Approved or Rejected
      # @param note [String, nil] optional review note, at most 2000 characters
      # @return [Hash] SignerIdentityReview, the same fields as {#identity_review}, with the decision recorded
      # @raise [Assinafy::ApiError] on failure; 400 unless InReview and awaiting signatures or identity review
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid IDs, decision or note
      # @see POST /documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/identity-verification/review
      # @example Approve a review with workspace credentials
      #   client.assignments.decide_identity_review('document-id', 'assignment-id', 'signer-id',
      #                                             decision: 'Approved', note: 'Identity checked')
      #   # Body: { 'decision' => 'Approved', 'note' => 'Identity checked' }
      #   # => the identity_review object with 'status' => 'Approved', 'images' => [],
      #   #    'reviewed_by' => { 'id' => 'user-id', 'name' => 'Example Reviewer' },
      #   #    'reviewed_at' => '2026-10-16T12:00:00Z', 'review_note' => 'Identity checked'
      def decide_identity_review(document_id, assignment_id, signer_id, decision:, note: nil)
        path = "#{signer_path(document_id, assignment_id, signer_id)}/identity-verification"
        require_one_of(decision, %w[Approved Rejected], 'Decision')
        unless note.nil? || (note.is_a?(String) && note.length <= 2000)
          raise ValidationError.new('Review note must be a String of at most 2000 characters')
        end

        call('Failed to decide signer identity review') do
          http_post("#{path}/review", body_params(decision: decision, note: note))
        end
      end

      # Create a single-use iframe URL for a signer marked embedded. Open it within five minutes.
      # The API key must belong to an owner or organizer of the workspace. Each signer of an assignment
      # can have 30 sessions per hour.
      #
      # @param document_id [String]
      # @param assignment_id [String]
      # @param signer_id [String]
      # @return [Hash] url and expires_at
      # @raise [Assinafy::ValidationError] on invalid IDs
      # @raise [Assinafy::ApiError] on a plan or role restriction, an unavailable document, or a 429 whose
      #   {ApiError#retry_after} gives the wait
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see POST /documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/embed-sessions
      # @example Create a session with workspace credentials (no request body)
      #   client.assignments.create_embed_session('document-id', 'assignment-id', 'signer-id')
      #   # => { 'url' => 'https://app.assinafy.com.br/embed/session-token',
      #   #      'expires_at' => '2026-11-11T12:05:00Z' }
      def create_embed_session(document_id, assignment_id, signer_id)
        path = signer_path(document_id, assignment_id, signer_id)

        call('Failed to create embed session') { http_post("#{path}/embed-sessions") }
      end

      # Exchange the token on Assinafy's embed page. Integrations normally load the session URL instead.
      # The token is spent even on 409; never retry this operation automatically.
      #
      # @param token [String] 64-character session token
      # @param parent_origin [String, nil] origin of the page hosting the iframe, at most 255 characters. It is
      #   recorded as reported and does not prove where the frame was hosted.
      # @return [Hash] signer_access_code, signer_id, document_id, verification_method and embed_origins
      # @raise [Assinafy::ValidationError] on an invalid token or parent origin
      # @raise [Assinafy::ApiError] on an unavailable document or expired/used token
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @see POST /embed/sessions/{token}/exchange
      # @example Exchange with the token as the only credential
      #   client.assignments.exchange_embed_session('a' * 64, parent_origin: 'https://app.example.com')
      #   # Body: { 'parent_origin' => 'https://app.example.com' }
      #   # => { 'signer_access_code' => 'access-code', 'signer_id' => 'signer-id',
      #   #      'document_id' => 'document-id', 'verification_method' => 'Email',
      #   #      'embed_origins' => ['https://app.example.com'] }
      def exchange_embed_session(token, parent_origin: nil)
        session_token = require_id(token, 'Embed session token')
        raise ValidationError.new('Embed session token must contain 64 characters') unless session_token.length == 64

        require_string(parent_origin, 'Parent origin', max_length: 255) unless parent_origin.nil?

        call('Failed to exchange embed session') do
          http_post("embed/sessions/#{session_token}/exchange", body_params(parent_origin: parent_origin),
                    workspace_auth: false)
        end
      end

      # Fetch the document a signer is being asked to sign (signer-access-code auth).
      #
      # @param signer_access_code  [String]
      # @param has_accepted_terms  [Boolean, nil]
      # @param expand [String, Array<String>, nil] envelope, require_scroll_to_end or both
      # @param document_id [String, nil] another document in the access code's envelope
      # @return [Hash] the document (id, account_id, name, status, artifacts, signing_url, ...) with an
      #   embedded current_signer and assignment (items filtered to the current signer); no pages array
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /sign
      # @example Read a scroll requirement while the code is open
      #   client.assignments.signer_document(signer_access_code: 'code', expand: 'require_scroll_to_end')
      #   # GET /sign?signer-access-code=code&expand=require_scroll_to_end
      #   # Adds 'require_scroll_to_end' => true or false to the document below.
      # @example Resolve the document a signer was invited to sign
      #   resource.signer_document(signer_access_code: "signer-access-code")
      #   # (no request body — signer-access-code is a query param)
      #   # => {
      #   #   "id" => "document-id", "account_id" => "account-id", "name" => "my_document.pdf",
      #   #   "status" => "metadata_ready",
      #   #   "artifacts" => { "original" => "https://.../download/original",
      #   #                    "thumbnail" => "https://.../thumbnail" },
      #   #   "is_closed" => false, "signing_url" => "%ui_base_url%/sign/doc1",
      #   #   "decline_reason" => nil, "declined_by" => nil,
      #   #   "is_signer_access_closed" => false,
      #   #   "certified_copy" => { "available" => false, "notification_method" => "Email",
      #   #                         "resends_left" => nil },
      #   #   "current_signer" => { "id" => "signer-id", "full_name" => "Signer Name",
      #   #     "email" => "signer@example.com", "has_accepted_terms" => false, "completed" => false,
      #   #     "verification_method" => "Email", "notification_methods" => ["Email"] },
      #   #   "assignment" => { "id" => "1", "method" => "virtual", "expires_at" => nil,
      #   #     "items" => [{ "id" => "assignment-item-id", "field" => { "type" => "virtual" }, ... }] }
      #   # } # ... (see docs for full shape)
      #   # Once the signer's access has closed, only the status remains:
      #   # => { "id" => "document-id", "name" => "my_document.pdf", "status" => "certificated",
      #   #      "is_signer_access_closed" => true,
      #   #      "certified_copy" => { "available" => true, "notification_method" => "Email",
      #   #                            "resends_left" => nil },
      #   #      "current_signer" => { "completed" => true } }
      def signer_document(signer_access_code:, has_accepted_terms: nil, expand: nil, document_id: nil)
        access_code = require_signer_access_code(signer_access_code)
        accepted = has_accepted_terms.nil? ? nil : require_boolean(has_accepted_terms, 'has_accepted_terms')
        require_id(document_id, 'Document ID') unless document_id.nil?
        expansion = expansions(expand, %w[envelope require_scroll_to_end])

        call('Failed to fetch signer assignment document') do
          http_get('sign',
                   { signer_access_code: access_code, has_accepted_terms: accepted, expand: expansion,
                     document_id: document_id },
                   workspace_auth: false)
        end
      end

      # Submit signatures for an assignment as a signer.
      # Virtual assignments send []. A missing required signature image returns 400 SignatureMissing.
      # Collect requires stored signature and initial images.
      # Omitted read-only/optional collect fields are filled or left empty by the API.
      # Use booleans for checkboxes, exact option text for choices, and numbers or text for numeric fields.
      # For optional items, nil sends JSON null and an omitted value stays absent.
      #
      # The API uses camelCase for this body. Callers may pass snake_case
      # (`item_id`, `field_id`, `page_id`, `value`) — this method maps them
      # to the API's `itemId`, `fieldId`, `pageId`, `value`.
      #
      # @param document_id        [String]
      # @param assignment_id      [String]
      # @param items              [Array<Hash>] [] for virtual; the API validates required collect values
      # @param signer_access_code [String]
      # @param scrolled_to_end [Boolean, nil] send true only when the signer reached the end of the document
      # @return [Hash] signing result: the signer's assignment with only their items,
      #   without signing URLs or other parties' contact details and government IDs
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /documents/{documentId}/assignments/{assignmentId}
      # @example Sign with snake_case keys — mapped to camelCase itemId/fieldId/pageId
      #   resource.sign("document-id", "assignment-id",
      #     [{ item_id: "assignment-item-id", field_id: "field-id",
      #        page_id: "page-id", value: "Signed by Example Signer" }],
      #     signer_access_code: "signer-access-code")
      #   # Request body the SDK sends (snake_case keys mapped to camelCase):
      #   # [{ "itemId" => "assignment-item-id", "fieldId" => "field-id",
      #   #    "pageId" => "page-id", "value" => "Signed by Example Signer" }]
      #   # => { 'resource' => 'assignment', 'id' => 'assignment-id', 'document_id' => 'document-id',
      #   #      'method' => 'collect', 'items' => [{ 'id' => 'assignment-item-id', 'completed' => true, ... }], ... }
      def sign(document_id, assignment_id, items, signer_access_code:, scrolled_to_end: nil)
        doc_id = require_id(document_id, 'Document ID')
        asg_id = require_id(assignment_id, 'Assignment ID')
        raise ValidationError.new('Assignment items must be an Array') unless items.is_a?(Array)

        body = items.map { |item| normalise_sign_item(item) }
        query = signing_query(signer_access_code, scrolled_to_end)

        call('Failed to sign assignment') do
          http_post("documents/#{doc_id}/assignments/#{asg_id}", body, query, workspace_auth: false)
        end
      end

      # Decline an assignment as a signer.
      #
      # @param document_id        [String]
      # @param assignment_id      [String]
      # @param decline_reason     [String]
      # @param signer_access_code [String]
      # @return [Array] empty array on success (the API returns no payload)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /documents/{documentId}/assignments/{assignmentId}/reject
      # @example Decline an assignment as the signer
      #   resource.decline("document-id", "assignment-id",
      #                    decline_reason: "I do not agree with clause 2.",
      #                    signer_access_code: "signer-access-code")
      #   # Request body the SDK sends: { "decline_reason" => "I do not agree with clause 2." }
      #   # => []
      def decline(document_id, assignment_id, decline_reason:, signer_access_code:)
        doc_id = require_id(document_id, 'Document ID')
        asg_id = require_id(assignment_id, 'Assignment ID')
        reason = require_string(decline_reason, 'Decline reason', max_length: 2000)
        access_code = require_signer_access_code(signer_access_code)

        call_array('Failed to decline assignment') do
          http_put("documents/#{doc_id}/assignments/#{asg_id}/reject",
                   body_params(decline_reason: reason),
                   { signer_access_code: access_code }, workspace_auth: false)
        end
      end

      # List the WhatsApp notifications that were sent for an assignment,
      # including the rendered template text.
      #
      # @param document_id   [String]
      # @param assignment_id [String]
      # @return [Array<Hash>] notification objects (sent_at, header, body, buttons[]{text}, phone_number,
      #   signer_id); empty array when no WhatsApp notifications were sent
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /documents/{documentId}/assignments/{assignmentId}/whatsapp-notifications
      # @example List WhatsApp notifications sent for an assignment
      #   resource.whatsapp_notifications("document-id", "assignment-id")
      #   # (no request body)
      #   # => [
      #   #   { "sent_at" => "2026-07-07T12:00:00Z",
      #   #     "header" => "Documento para assinatura: Contrato de Servico",
      #   #     "body" => "Oi, Maria.\n\nJoao Silva enviou um documento...",
      #   #     "buttons" => [{ "text" => "Abrir documento" }],
      #   #     "phone_number" => "+15555550100", "signer_id" => "signer-id" }
      #   # ]
      #   # => [] # when no WhatsApp notifications were sent (e.g. email-only assignment)
      def whatsapp_notifications(document_id, assignment_id)
        doc_id = require_id(document_id, 'Document ID')
        asg_id = require_id(assignment_id, 'Assignment ID')

        call_array('Failed to list WhatsApp notifications') do
          http_get("documents/#{doc_id}/assignments/#{asg_id}/whatsapp-notifications")
        end
      end

      private

      def replacement_path(document_id, signer_id)
        doc_id = require_id(document_id, 'Document ID')
        sid    = require_id(signer_id, 'Signer ID')
        "documents/#{doc_id}/signers/#{sid}/replacement"
      end

      def signer_path(document_id, assignment_id, signer_id)
        doc_id = require_id(document_id, 'Document ID')
        asg_id = require_id(assignment_id, 'Assignment ID')
        sid    = require_id(signer_id, 'Signer ID')
        "documents/#{doc_id}/assignments/#{asg_id}/signers/#{sid}"
      end

      def normalise_sign_item(item)
        normalised = require_payload(item, 'Assignment item').each_with_object({}) do |(key, value), result|
          raw = key.to_s
          result[SIGN_ITEM_KEY_MAP.fetch(raw, raw)] = value
        end

        %w[itemId fieldId pageId].each do |key|
          require_id(normalised[key], "Assignment item #{key}")
        end
        value = normalised['value']
        unless value.nil? || value.is_a?(String) || value.is_a?(Integer) ||
               (value.is_a?(Float) && value.finite?) || [true, false].include?(value)
          raise ValidationError.new('Assignment item value must be text, a finite number, a boolean or nil')
        end

        normalised
      end
    end
  end
end
