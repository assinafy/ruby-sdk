# frozen_string_literal: true

module Assinafy
  module Resources
    # Groups documents into one invitation while retaining each document's signatures and artifacts.
    class EnvelopeResource < BaseResource
      # @param params [Hash] search, status (open/closed), page, per_page
      # @param account_id_override [String, nil]
      # @return [Hash] paginated DocumentEnvelope objects
      # @raise [ValidationError] on invalid filters or account ID
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see GET /accounts/{accountId}/envelopes
      # @example
      #   client.envelopes.list(status: 'open') # GET .../envelopes?status=open; no body
      #   # => { data: [{ 'id' => 'envelope-id', 'name' => 'Contract', 'documents' => [],
      #   #      'message' => nil, 'counts' => nil, 'signing_urls' => [], 'created_at' => '2026-11-11T12:00:00Z' }] }
      def list(params = {}, account_id_override = nil)
        query = query_params(params)
        require_one_of(query['status'], %w[open closed], 'status') if query.key?('status')
        if query.key?('search') && !query['search'].is_a?(String)
          raise ValidationError.new('search must be a String')
        end

        call_list('Failed to list envelopes') { http_get(envelopes_path(account_id_override), query) }
      end

      # @param payload [Hash] EnvelopeCreateRequest with name, signers, documents and optional
      #   message, reminder, max_total_credits, allow_handoff, require_signature_image, hide_signers and
      #   hide_signer_count. These settings and each signer's `sign_as` apply to all documents, including
      #   later additions. Every document must belong to the same team, or to none.
      # @param account_id_override [String, nil]
      # @param idempotency_key [String, nil] reuse after a lost response to avoid creating or charging twice
      # @return [Hash] DocumentEnvelope; notification failure does not undo creation
      # @raise [ValidationError] on invalid payload, key or IDs
      # @raise [ApiError, NetworkError] on API or transport failure; `429` (`FreePlanEmailLimit`, with
      #   Retry-After) once a free plan reaches its daily signer email limit
      # @see POST /accounts/{accountId}/envelopes
      # @example
      #   client.envelopes.create({ name: 'Contract', signers: [{ id: 'signer-id' }],
      #     documents: [{ id: 'document-id', signer_ids: ['signer-id'] }] }, idempotency_key: 'request-id')
      #   # POST body: { "name": "Contract", "signers": [{ "id": "signer-id" }],
      #   #   "documents": [{ "id": "document-id", "signer_ids": ["signer-id"] }] }
      #   # => { 'resource' => 'envelope', 'id' => 'envelope-id', 'name' => 'Contract', 'message' => nil,
      #   #      'documents' => [{ 'id' => 'document-id', 'position' => 1, 'name' => 'contract.pdf',
      #   #        'status' => 'pending_signature', 'signers' => [],
      #   #        'artifacts' => {
      #   #          'original' => 'https://api.assinafy.com.br/v1/documents/document-id/download/original' } }],
      #   #      'counts' => { 'pending_signature' => 1 }, 'signing_urls' => [],
      #   #      'created_at' => '2026-11-11T12:00:00Z' }
      def create(payload, account_id_override = nil, idempotency_key: nil)
        body = create_payload(payload)
        path = envelopes_path(account_id_override)
        headers = idempotency_headers(idempotency_key)
        call('Failed to create envelope') { http_post(path, body, headers: headers) }
      end

      # @param payload [Hash] the same EnvelopeCreateRequest as create
      # @param account_id_override [String, nil]
      # @return [Hash] CostEstimate; creates and charges nothing
      # @raise [ValidationError] on invalid payload or IDs
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see POST /accounts/{accountId}/envelopes/estimate-cost
      # @example
      #   client.envelopes.estimate_cost(name: 'Contract', signers: [{ id: 'signer-id' }],
      #     documents: [{ id: 'document-id', signer_ids: ['signer-id'] }])
      #   # POST body: { "name": "Contract", "signers": [{ "id": "signer-id" }],
      #   #   "documents": [{ "id": "document-id", "signer_ids": ["signer-id"] }] }
      #   # => { 'documents' => 1, 'credits' => 0, 'needs_extra_document' => false, 'extra_document_cost' => 0,
      #   #      'total_credits' => 0, 'breakdown' => [], 'document_balance' => 62, 'credit_balance' => 0,
      #   #      'has_sufficient_resources' => true, 'blocking_reason' => nil, 'message' => nil }
      def estimate_cost(payload, account_id_override = nil)
        body = create_payload(payload)
        path = "#{envelopes_path(account_id_override)}/estimate-cost"
        call('Failed to estimate envelope cost') { http_post(path, body) }
      end

      # Schedule an envelope; no invitations or charges occur until it is sent. Requires documents:write.
      # No idempotency header is supported.
      # @param payload [Hash] the same EnvelopeCreateRequest as create
      # @param account_id_override [String, nil]
      # @param send_at [String, Integer] from one hour to 90 days ahead; absent offset means UTC
      # @return [Hash] ScheduledSend; each deadline must be at least two hours after send_at
      # @raise [ValidationError] on invalid payload, IDs or timing
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see POST /accounts/{accountId}/scheduled-sends
      # @example
      #   client.envelopes.schedule({ name: 'Contract', signers: [{ id: 'signer-id' }],
      #     documents: [{ id: 'document-id', signer_ids: ['signer-id'] }] }, send_at: (Time.now + 7200).to_i)
      #   # POST body: { "name": "Contract", "signers": [{ "id": "signer-id" }],
      #   #   "documents": [{ "id": "document-id", "signer_ids": ["signer-id"] }], "send_at": 1796126400 }
      #   # => { 'resource' => 'scheduled_send', 'id' => 'send-id', 'type' => 'envelope',
      #   #      'document_ids' => ['document-id'], 'status' => 'pending', 'send_at' => '2026-12-01T12:00:00Z',
      #   #      'assignment_id' => nil, 'envelope_id' => nil, 'failure_reason' => nil,
      #   #      'next_attempt_at' => nil, 'created_at' => '2026-12-01T10:00:00Z', 'processed_at' => nil }
      def schedule(payload, account_id_override = nil, send_at:)
        time = ScheduledSendResource.require_send_at(send_at)
        raw = body_params(require_payload(payload))
        raw['documents'] = require_array(raw['documents'], 'documents').map do |document|
          entry = require_payload(document, 'Envelope document').dup
          if entry.key?('expires_at')
            entry['expires_at'] = ScheduledSendResource.scheduled_expiration(entry['expires_at'], time)
          end
          entry
        end
        body = create_payload(raw).merge('send_at' => send_at)
        path = "accounts/#{account_id(account_id_override)}/scheduled-sends"
        call('Failed to schedule envelope') { http_post(path, body) }
      end

      # @param envelope_id [String]
      # @param account_id_override [String, nil]
      # @return [Hash] DocumentEnvelope (see create for its complete shape)
      # @raise [ValidationError] on invalid IDs
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see GET /accounts/{accountId}/envelopes/{envelopeId}
      # @example
      #   client.envelopes.get('envelope-id') # GET .../envelopes/envelope-id; no body
      #   # => { 'id' => 'envelope-id', 'name' => 'Contract', 'message' => nil, 'documents' => [],
      #   #      'counts' => nil, 'signing_urls' => [], 'created_at' => '2026-11-11T12:00:00Z' }
      def get(envelope_id, account_id_override = nil)
        path = envelope_path(envelope_id, account_id_override)
        call('Failed to get envelope') { http_get(path) }
      end

      # @param envelope_id [String]
      # @param payload [Hash] name, message (nil clears), document_ids in desired order
      # @param account_id_override [String, nil]
      # @return [Hash] updated DocumentEnvelope
      # @raise [ValidationError] on invalid payload or IDs
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see PATCH /accounts/{accountId}/envelopes/{envelopeId}
      # @example
      #   client.envelopes.update('envelope-id', message: nil)
      #   # PATCH body: { "message": null }
      #   # => { 'id' => 'envelope-id', 'name' => 'Contract', 'message' => nil, 'documents' => [],
      #   #      'counts' => nil, 'signing_urls' => [], 'created_at' => '2026-11-11T12:00:00Z' }
      def update(envelope_id, payload, account_id_override = nil)
        body = require_payload(payload).transform_keys(&:to_s)
        require_keys!(body, %w[name message document_ids])
        validate_name!(body['name']) if body.key?('name')
        validate_message!(body['message'])
        unique_ids!(body['document_ids'], 'document_ids') if body.key?('document_ids')
        path = envelope_path(envelope_id, account_id_override)
        call('Failed to update envelope') { http_patch(path, body) }
      end

      # @param envelope_id [String]
      # @param account_id_override [String, nil]
      # @return [nil] deletes only the closed envelope; its documents remain
      # @raise [ValidationError] on invalid IDs
      # @raise [ApiError, NetworkError] on API or transport failure (409 while open)
      # @see DELETE /accounts/{accountId}/envelopes/{envelopeId}
      # @example
      #   client.envelopes.delete('envelope-id') # DELETE .../envelopes/envelope-id; no body
      #   # => nil
      def delete(envelope_id, account_id_override = nil)
        path = envelope_path(envelope_id, account_id_override)
        call_void('Failed to delete envelope') { http_delete(path) }
      end

      # @param envelope_id [String]
      # @param params [Hash] sort, page, per_page
      # @param account_id_override [String, nil]
      # @return [Hash] paginated EnvelopeActivity objects
      # @raise [ValidationError] on invalid IDs or query shape
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see GET /accounts/{accountId}/envelopes/{envelopeId}/activities
      # @example
      #   client.envelopes.activities('envelope-id', per_page: 20)
      #   # GET .../envelopes/envelope-id/activities?per-page=20; no body
      #   # => { data: [{ 'document_id' => 'document-id', 'document_name' => 'contract.pdf',
      #   #      'event' => 'signature_requested', 'created_at' => '2026-11-11T12:00:00Z' }] }
      def activities(envelope_id, params = {}, account_id_override = nil)
        path = "#{envelope_path(envelope_id, account_id_override)}/activities"
        query = query_params(params)
        call_list('Failed to list envelope activities') { http_get(path, query) }
      end

      # @param envelope_id [String]
      # @param artifact [String] original, certificated, certificate-page, pades or bundle
      # @param account_id_override [String, nil]
      # @return [String] binary ZIP of available document artifacts in envelope order
      # @raise [ValidationError] on invalid IDs or artifact
      # @raise [ApiError, NetworkError] on API or transport failure (404 if no artifact exists)
      # @see GET /accounts/{accountId}/envelopes/{envelopeId}/download/{artifactName}
      # @example
      #   client.envelopes.download('envelope-id', 'original')
      #   # GET .../envelopes/envelope-id/download/original; no body; => binary ZIP bytes
      def download(envelope_id, artifact = 'certificated', account_id_override = nil)
        require_one_of(artifact, DocumentResource::ARTIFACT_TYPES, 'artifact')
        path = "#{envelope_path(envelope_id, account_id_override)}/download/#{artifact}"
        call_binary('Failed to download envelope') { http_get(path) }
      end

      # @param envelope_id [String]
      # @param account_id_override [String, nil]
      # @return [Array<Hash>] each document's id, status and cancelled flag; repeatable
      # @raise [ValidationError] on invalid IDs
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see PUT /accounts/{accountId}/envelopes/{envelopeId}/cancel
      # @example
      #   client.envelopes.cancel('envelope-id') # PUT .../envelopes/envelope-id/cancel; no body
      #   # => [{ 'id' => 'document-id', 'status' => 'rejected_by_user', 'cancelled' => true }]
      def cancel(envelope_id, account_id_override = nil)
        path = "#{envelope_path(envelope_id, account_id_override)}/cancel"
        call_array('Failed to cancel envelope') { http_put(path) }
      end

      # @param envelope_id [String]
      # @param signer_id [String]
      # @param account_id_override [String, nil]
      # @return [Hash] is_sent, envelope_id, signer_id; paid notifications are charged
      # @raise [ValidationError] on invalid IDs
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see PUT /accounts/{accountId}/envelopes/{envelopeId}/signers/{signerId}/resend
      # @example
      #   client.envelopes.resend_notification('envelope-id', 'signer-id')
      #   # PUT .../envelopes/envelope-id/signers/signer-id/resend; no body
      #   # => { 'is_sent' => true, 'envelope_id' => 'envelope-id', 'signer_id' => 'signer-id' }
      def resend_notification(envelope_id, signer_id, account_id_override = nil)
        sid = require_id(signer_id, 'Signer ID')
        path = "#{envelope_path(envelope_id, account_id_override)}/signers/#{sid}/resend"
        call('Failed to resend envelope invitation') { http_put(path) }
      end

      # Estimate one reminder for the whole envelope without sending or charging.
      # @param envelope_id [String]
      # @param signer_id [String]
      # @param account_id_override [String, nil]
      # @return [Hash] ResendCostEstimate; does not check reminder timing eligibility
      # @raise [ValidationError] on invalid IDs
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see POST /accounts/{accountId}/envelopes/{envelopeId}/signers/{signerId}/estimate-resend-cost
      # @example
      #   client.envelopes.estimate_resend_cost('envelope-id', 'signer-id') # POST; no body
      #   # => { 'total' => 0, 'breakdown' => [], 'credit_balance' => 100, 'has_sufficient_credits' => true }
      def estimate_resend_cost(envelope_id, signer_id, account_id_override = nil)
        sid = require_id(signer_id, 'Signer ID')
        path = "#{envelope_path(envelope_id, account_id_override)}/signers/#{sid}/estimate-resend-cost"
        call('Failed to estimate envelope reminder cost') { http_post(path) }
      end

      # @param envelope_id [String]
      # @param payload [Hash] EnvelopeDocumentRequest plus optional max_total_credits
      # @param account_id_override [String, nil]
      # @return [Hash] DocumentEnvelope; notifies the chosen existing envelope signers
      # @raise [ValidationError] on invalid payload or IDs
      # @raise [ApiError, NetworkError] on API or transport failure
      # @see POST /accounts/{accountId}/envelopes/{envelopeId}/documents
      # @example
      #   client.envelopes.add_document('envelope-id', id: 'document-id', signer_ids: ['signer-id'])
      #   # POST body: { "id": "document-id", "signer_ids": ["signer-id"] }
      #   # => DocumentEnvelope, as returned by create, with the document appended
      def add_document(envelope_id, payload, account_id_override = nil)
        body = document_payload(payload)
        validate_totals!([body])
        path = "#{envelope_path(envelope_id, account_id_override)}/documents"
        call('Failed to add envelope document') { http_post(path, body) }
      end

      # @param envelope_id [String]
      # @param document_id [String]
      # @param account_id_override [String, nil]
      # @return [Hash] DocumentEnvelope; removes and cancels the open document, notifying its recipients
      # @raise [ValidationError] on invalid IDs
      # @raise [ApiError, NetworkError] on API or transport failure (409 if document is closed)
      # @see DELETE /accounts/{accountId}/envelopes/{envelopeId}/documents/{documentId}
      # @example
      #   client.envelopes.remove_document('envelope-id', 'document-id')
      #   # DELETE .../envelopes/envelope-id/documents/document-id; no body
      #   # => { 'id' => 'envelope-id', 'name' => 'Contract', 'message' => nil, 'documents' => [],
      #   #      'counts' => nil, 'signing_urls' => [], 'created_at' => '2026-11-11T12:00:00Z' }
      def remove_document(envelope_id, document_id, account_id_override = nil)
        id = require_id(document_id, 'Document ID')
        path = "#{envelope_path(envelope_id, account_id_override)}/documents/#{id}"
        call('Failed to remove envelope document') { http_delete(path) }
      end

      # Move the entire envelope, including its documents.
      # @param envelope_id [String] envelope ID
      # @param team_id [String, nil] destination team, or nil for the whole workspace (owner only)
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] updated envelope
      # @raise [ValidationError] for invalid IDs
      # @raise [ApiError, NetworkError] on request failure
      # @see PUT /accounts/{accountId}/envelopes/{envelopeId}/team
      # @example Body {"team_id":null}
      #   client.envelopes.set_team('env', nil)
      #   # => { 'id' => 'env', 'team_id' => nil, 'documents' => [{ 'id' => 'doc' }] }
      def set_team(envelope_id, team_id, account_id_override = nil)
        move_to_team("#{envelope_path(envelope_id, account_id_override)}/team", team_id)
      end

      private

      def envelopes_path(override)
        "accounts/#{account_id(override)}/envelopes"
      end

      def envelope_path(envelope_id, override)
        "#{envelopes_path(override)}/#{require_id(envelope_id, 'Envelope ID')}"
      end

      def require_keys!(body, allowed)
        if body.empty? || (body.keys - allowed).any?
          raise ValidationError.new("Provide only envelope fields: #{allowed.join(', ')}")
        end
      end

      def validate_name!(name)
        require_string(name, 'Name', max_length: 255)
        raise ValidationError.new('Name cannot contain <') if name.include?('<')
      end

      def validate_message!(message)
        raise ValidationError.new('message must be a String or nil') unless message.nil? || message.is_a?(String)
      end

      def create_payload(payload)
        body = body_params(require_payload(payload))
        require_keys!(body, %w[name message reminder max_total_credits signers documents allow_handoff
                               require_signature_image hide_signers hide_signer_count])
        %w[allow_handoff require_signature_image].each do |key|
          require_boolean(body[key], key) if body.key?(key)
        end
        validate_name!(body['name'])
        validate_message!(body['message'])
        require_one_of(body['reminder'], AssignmentResource::REMINDERS, 'reminder') if body.key?('reminder')
        Utils.require_credit_ceiling(body['max_total_credits'])
        body['signers'] = bounded_items(body['signers'], 'signers').map { |signer| envelope_signer(signer) }
        privacy = body.slice('hide_signers', 'hide_signer_count')
        body['documents'] = bounded_items(body['documents'], 'documents').map do |document|
          document_payload(document, body['signers'], privacy)
        end
        validate_membership!(body)
        validate_totals!(body['documents'])
        body
      end

      def validate_membership!(body)
        ids = unique_ids!(body['signers'].map { |signer| signer['id'] }, 'signers')
        unique_ids!(body['documents'].map { |document| document['id'] }, 'documents')
        used = body['documents'].flat_map { |document| document['signer_ids'] }.uniq
        raise ValidationError.new('Every envelope signer must be on a document') unless used.sort == ids.sort
      end

      def validate_totals!(documents)
        copies = documents.sum { |doc| doc.fetch('copy_receiver_ids', []).size }
        raise ValidationError.new('An envelope supports at most 100 copy receivers') if copies > 100

        fields = documents.sum do |doc|
          next doc['signer_ids'].size unless doc['method'].to_s == 'collect'

          doc['entries'].sum { |entry| entry['fields'].size }
        end
        raise ValidationError.new('An envelope supports at most 2000 fields') if fields > 2000
      end

      def bounded_items(value, label)
        items = require_array(value, label)
        raise ValidationError.new("An envelope supports at most 20 #{label}") if items.length > 20

        items
      end

      def envelope_signer(signer)
        require_payload(signer, 'Envelope signer')
        require_keys!(signer, %w[id verification_method notification_methods embedded sign_as])
        require_id(signer['id'], 'Signer ID')
        AssignmentResource.build_payload(signers: [signer]).fetch('signers').first
      end

      def document_payload(payload, signers = nil, privacy = {})
        body = body_params(require_payload(payload, 'Envelope document'))
        allowed = %w[id method entries signer_ids expires_at copy_receiver_ids]
        allowed << 'max_total_credits' unless signers
        require_keys!(body, allowed)
        require_id(body['id'], 'Document ID')
        ids = unique_ids!(body['signer_ids'], 'signer_ids')
        selected = signers ? signers.select { |signer| ids.include?(signer['id']) } : ids
        if signers && selected.length != ids.length
          raise ValidationError.new('Document signers must belong to the envelope')
        end

        deadline = body['expires_at']
        deadline = deadline.to_i if deadline.is_a?(Float) && deadline.finite?
        AssignmentResource.build_payload(
          { method: body.fetch('method', 'virtual'), signers: selected, entries: body['entries'],
            expires_at: deadline, copy_receiver_ids: body['copy_receiver_ids'], **privacy }, require_signers: true
        )
        Utils.require_credit_ceiling(body['max_total_credits'])
        body
      end
    end
  end
end
