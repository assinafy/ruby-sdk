# frozen_string_literal: true

module Assinafy
  module Resources
    # Workspace-scoped tag management.
    #
    # Tags are labels that can be attached to documents and templates for
    # filtering and organization.
    #
    # See https://api.assinafy.com.br/v1/docs#tag for the full
    # documentation of these endpoints.
    class TagResource < BaseResource
      # List tags in the workspace, ordered alphabetically by name.
      #
      # @param params [Hash] search, sort, page, per_page and expand, an Array or comma-separated String of
      #   in_use, documents_count, templates_count and default_for_templates_count
      # @param account_id_override [String, nil]
      # @return [Hash{Symbol=>Array,Hash}] `{ data: [...], meta: { ... } }`; `meta` is absent when the
      #   response carries no pagination headers
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{account_id}/tags
      # @example List tags matching a search term
      #   # Request: GET /accounts/{account_id}/tags?search=doc
      #   client.tags.list(search: 'doc')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     data: [
      #       {
      #         'id' => 'tag-id-4',
      #         'name' => 'customer-agreement',
      #         'color' => nil,
      #         'created_at' => '2026-06-05T16:33:35Z',
      #         'updated_at' => '2026-06-05T16:33:35Z'
      #       }
      #       # ... (each entry also carries 'resource' => 'tag')
      #     ],
      #     meta: { current_page: 1, per_page: 3, total: 13, last_page: 5 }
      #   }
      def list(params = {}, account_id_override = nil)
        acc_id = account_id(account_id_override)

        call_list('Failed to list tags') do
          http_get("accounts/#{acc_id}/tags", params)
        end
      end

      # Create a tag in the workspace.
      #
      # Returns 409 Conflict if a tag with the same name already exists, ignoring case and accents.
      #
      # @param payload [Hash]
      # @option payload [String] :name  required tag display name
      # @option payload [String, nil] :color optional 6-digit hex color; a leading `#` is accepted and
      #   removed before sending
      # @param account_id_override [String, nil]
      # @param options [Hash] the same fields as keywords
      # @option options [String] :idempotency_key sent as the Idempotency-Key header; reuse it after a lost
      #   response to get the tag created by the first request instead of a second one
      # @return [Hash] the created tag object
      # @raise [Assinafy::ValidationError] if `:name` is missing or blank
      # @see POST /accounts/{account_id}/tags
      # @example Create a tag
      #   # Request: POST /accounts/{account_id}/tags
      #   # Body: { "name": "Contracts", "color": "ff8800" }
      #   client.tags.create(name: 'Contracts', color: 'ff8800')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'resource' => 'tag',
      #     'id' => 'tag-id',
      #     'name' => 'Contracts',
      #     'color' => 'ff8800',
      #     'created_at' => '2026-06-05T21:21:19Z',
      #     'updated_at' => '2026-06-05T21:21:19Z'
      #   }
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      def create(payload = {}, account_id_override = nil, **options)
        params, headers = creation_request(payload, options, 'Tag payload')
        acc_id = account_id(account_id_override)
        body   = tag_payload(params, require_name: true)

        call('Failed to create tag') do
          http_post("accounts/#{acc_id}/tags", body, headers: headers)
        end
      end

      # Update a tag's name and/or color. Documents and templates already
      # attached to the tag keep their relationship; only the tag's own
      # attributes change. Returns 409 Conflict if another tag already uses
      # the new name (case-insensitive).
      #
      # At least one of `:name` or `:color` must be supplied: an empty payload
      # raises, and a blank `:name` raises.
      #
      # @param tag_id [String]
      # @param payload [Hash]
      # @option payload [String] :name optional new name
      # @option payload [String, nil] :color optional new 6-digit hex color (a leading `#` is removed);
      #   nil clears it
      # @param account_id_override [String, nil]
      # @return [Hash] the updated tag object
      # @raise [Assinafy::ValidationError] if the payload is empty or `:name` is blank
      # @see PUT /accounts/{account_id}/tags/{tag_id}
      # @example Rename a tag and recolor it
      #   # Request: PUT /accounts/{account_id}/tags/{tag_id}
      #   # Body: { "name": "Sales Contracts", "color": "112233" }
      #   client.tags.update('tag-id',
      #                      name: 'Sales Contracts', color: '112233')
      #
      #   # Response (unwrapped data payload):
      #   {
      #     'resource' => 'tag',
      #     'id' => 'tag-id',
      #     'name' => 'Sales Contracts',
      #     'color' => '112233',
      #     'created_at' => '2026-06-05T21:21:19Z',
      #     'updated_at' => '2026-06-05T22:00:00Z'
      #   }
      # @example Clear a tag's color (pass nil explicitly)
      #   # Request: PUT /accounts/{account_id}/tags/{tag_id}
      #   # Body: { "color": null }
      #   client.tags.update('tag-id', color: nil)
      #   #=> { 'resource' => 'tag', 'id' => 'tag-id', 'color' => nil, ... }
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      def update(tag_id, payload, account_id_override = nil)
        acc_id = account_id(account_id_override)
        tid    = require_id(tag_id, 'Tag ID')
        body   = tag_payload(payload, require_name: false)

        call('Failed to update tag') do
          http_put("accounts/#{acc_id}/tags/#{tid}", body)
        end
      end

      # Delete a tag. By default, deletion fails with 409 Conflict if the tag
      # is attached to any document or template. Pass `force: true` to detach
      # it from everything and delete it; the documents and templates
      # themselves are not deleted.
      #
      # @param tag_id [String]
      # @param account_id_override [String, nil]
      # @param force [Boolean]
      # @return [Hash] `{ 'deleted' => true }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see DELETE /accounts/{account_id}/tags/{tag_id}
      # @example Delete a tag, detaching it from documents and templates first
      #   # Request: DELETE /accounts/{account_id}/tags/{tag_id}?force=true
      #   client.tags.delete('tag-id', force: true)
      #
      #   # Response (unwrapped data payload):
      #   { 'deleted' => true }
      def delete(tag_id, account_id_override = nil, force: false)
        acc_id = account_id(account_id_override)
        tid    = require_id(tag_id, 'Tag ID')
        force  = require_boolean(force, 'force')
        params = force ? { force: true } : {}

        call('Failed to delete tag') do
          http_delete("accounts/#{acc_id}/tags/#{tid}", params)
        end
      end

      private

      def tag_payload(payload, require_name:)
        body = nullable_body(require_payload(payload, 'Tag payload'), %w[color])

        require_tag_name(body['name']) if require_name || body.key?('name')
        unless body['color'].nil? || (!require_name && body['color'] == '')
          color = require_string(body['color'], 'Tag color')
          raise ValidationError.new('Tag color must be a 6-digit hex color') unless color.match?(/\A#?[0-9a-f]{6}\z/i)

          body['color'] = color.delete_prefix('#')
        end

        if !require_name && body.empty?
          raise ValidationError.new('Provide at least one of name or color to update')
        end

        body
      end
    end
  end
end
