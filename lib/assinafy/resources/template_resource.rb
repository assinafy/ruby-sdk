# frozen_string_literal: true

module Assinafy
  module Resources
    # Templates — reusable document blueprints with roles and field placements.
    #
    # See https://api.assinafy.com.br/v1/docs#template for the documentation
    # of the Template Object and its related endpoints.
    class TemplateResource < BaseResource
      # List templates with pagination metadata.
      #
      # @param params [Hash] `search`, `status`, `tags`, `sort`, `page` and `per_page` filters, and
      #   `expand: 'default_document_tags'` for the tags each new document gets. `status` and `tags` (IDs)
      #   accept an Array or a comma-separated String.
      # @param account_id_override [String, nil]
      # @return [Hash{Symbol=>Array,Hash}] `{ data: [Template, ...], meta: { current_page:, per_page:, ... } }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{account_id}/templates
      #
      # @example Search templates and read pagination metadata
      #   client.templates.list(search: 'contract', per_page: 3)
      #   # Returns the unwrapped { data:, meta: } payload:
      #   # {
      #   #   data: [
      #   #     {
      #   #       "id" => "template-id",
      #   #       "name" => "sample-contract-one-page.pdf",
      #   #       "document_name" => "sample-contract-one-page.pdf",
      #   #       "message" => nil,
      #   #       "status" => "Ready",
      #   #       "pages" => [{ "id" => "template-page-id", "number" => 1, "fields" => [] }],
      #   #       "roles" => [{ "id" => "role-id", "name" => "TemplateEditor" }],
      #   #       "tags" => [{ "id" => "tag-id-3", "name" => "HR" }],
      #   #       "created_at" => "2024-07-19T15:23:03Z",
      #   #       "updated_at" => "2024-07-19T15:23:03Z"
      #   #     }
      #   #     # ... (each entry is a Template Object; see docs for full shape)
      #   #   ],
      #   #   meta: { current_page: 1, per_page: 3, total: 0, last_page: 0 }
      #   # }
      def list(params = {}, account_id_override = nil)
        acc_id = account_id(account_id_override)

        call_list('Failed to list templates') do
          http_get("accounts/#{acc_id}/templates", params)
        end
      end

      # Fetch a template by ID.
      #
      # @param template_id         [String]
      # @param account_id_override [String, nil]
      # @return [Hash] the unwrapped Template Object
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{account_id}/templates/{template_id}
      #
      # @example Fetch a single template (includes default_document_tags, omitted from #list)
      #   client.templates.get('template-id')
      #   # Returns the unwrapped Template Object:
      #   # {
      #   #   "resource" => "template",
      #   #   "id" => "template-id",
      #   #   "name" => "sample-contract-one-page.pdf",
      #   #   "document_name" => "sample-contract-one-page.pdf",
      #   #   "message" => nil,
      #   #   "status" => "Ready",
      #   #   "pages" => [
      #   #     {
      #   #       "id" => "template-page-id", "number" => 1, "height" => 2100, "width" => 1275,
      #   #       "download_url" => "https://api.assinafy.com.br/v1/accounts/1a/templates/.../pages/.../download",
      #   #       "fields" => []
      #   #     }
      #   #   ],
      #   #   "roles" => [{ "id" => "fa7f3e525bfe", "name" => "TemplateEditor", "assignment_type" => "Editor" }],
      #   #   "tags" => [{ "id" => "tag-id-3", "name" => "HR" }],
      #   #   "default_document_tags" => [],
      #   #   "created_at" => "2024-07-19T15:23:03Z",
      #   #   "updated_at" => "2024-07-19T15:23:03Z"
      #   # }
      def get(template_id, account_id_override = nil)
        path = template_path(template_id, account_id_override)

        call('Failed to fetch template') do
          http_get(path)
        end
      end

      # Move a template and its future sends. Existing documents keep their team.
      # OAuth applications need `templates:write`.
      #
      # @param template_id [String] existing template
      # @param team_id [String, nil] destination team, or nil for workspace visibility (owner only)
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] the updated Template
      # @raise [ValidationError] for invalid IDs
      # @raise [ApiError] when the API refuses the move
      # @raise [NetworkError] on transport or TLS failure
      # @see PUT /accounts/{accountId}/templates/{templateId}/team
      # @example Body {"team_id":"legal"}
      #   client.templates.set_team('template-id', 'legal')
      #   # => { 'resource' => 'template', 'id' => 'template-id', 'team_id' => 'legal',
      #   #      'name' => 'Contract', 'document_name' => 'contract.pdf', 'message' => nil,
      #   #      'status' => 'Uploaded', 'pages' => [], 'tags' => [],
      #   #      'roles' => [{ 'id' => 'role-id', 'name' => 'TemplateEditor', 'assignment_type' => 'Editor' }],
      #   #      'created_at' => '2026-07-20T15:57:18Z', 'updated_at' => '2026-07-20T15:57:19Z' }
      def set_team(template_id, team_id, account_id_override = nil)
        move_to_team("#{template_path(template_id, account_id_override)}/team", team_id)
      end

      # Create a template by uploading a source document. The endpoint requires a
      # `multipart/form-data` file upload (verified live) — the template name
      # defaults to the uploaded file's name and an `Editor` role is created
      # automatically.
      #
      # @param source [String, Hash] a path to a PDF, or a Hash with `:file_path`
      #   (path) **or** `:buffer` + `:file_name` (raw bytes).
      # @param options [Hash] additional multipart form fields (e.g. `:message`)
      # @param account_id_override [String, nil]
      # @return [Hash] the unwrapped Template Object for the created template
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /accounts/{account_id}/templates
      #
      # @example Create a template from a PDF on disk
      #   client.templates.create('/path/to/contract.pdf')
      #   # Request: POST /accounts/{account_id}/templates (multipart/form-data)
      #   # Body: file=<binary application/pdf>
      #   # Returns the unwrapped Template Object:
      #   # {
      #   #   "resource" => "template",
      #   #   "id" => "template-id-2",
      #   #   "name" => "contract.pdf",
      #   #   "document_name" => "contract.pdf",
      #   #   "message" => nil,
      #   #   "status" => "Uploaded",
      #   #   "pages" => [],
      #   #   "roles" => [{ "id" => "role-id-2", "name" => "TemplateEditor",
      #   #                 "assignment_type" => "Editor", "created_at" => "2026-07-20T15:57:19Z",
      #   #                 "updated_at" => "2026-07-20T15:57:19Z" }],
      #   #   "tags" => [],
      #   #   "created_at" => "2026-07-20T15:57:18Z",
      #   #   "updated_at" => "2026-07-20T15:57:19Z"
      #   # }
      def create(source, options = {}, account_id_override = nil)
        acc_id            = account_id(account_id_override)
        options           = require_payload(options, 'Template options')
        buffer, file_name = read_source(source, max_bytes: MAX_UPLOAD_BYTES)
        validate_document_source!(buffer, file_name)

        payload = { file: file_part(buffer, file_name) }
        options.each { |key, value| payload[key.to_s] = value unless value.nil? }

        call('Failed to create template') do
          http_post("accounts/#{acc_id}/templates", payload)
        end
      end

      # Update a template.
      #
      # @param template_id         [String]
      # @param payload             [Hash]
      # @param account_id_override [String, nil]
      # @return [Hash] the unwrapped Template Object for the updated template
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /accounts/{account_id}/templates/{template_id}
      #
      # @example Rename a template and set its default invitation message
      #   client.templates.update('template-id', name: 'Renamed', message: 'Please sign')
      #   # JSON body sent: { "name": "Renamed", "message": "Please sign" }
      #   # Returns the unwrapped Template Object:
      #   # {
      #   #   "resource" => "template",
      #   #   "id" => "template-id",
      #   #   "name" => "Renamed",
      #   #   "document_name" => "sample-contract-one-page.pdf",
      #   #   "message" => "Please sign",
      #   #   "status" => "Ready",
      #   #   "created_at" => "2024-07-19T15:23:03Z",
      #   #   "updated_at" => "2024-07-19T16:00:00Z"
      #   #   # ... (full Template Object: pages, roles, tags; see docs for full shape)
      #   # }
      def update(template_id, payload, account_id_override = nil)
        path = template_path(template_id, account_id_override)
        body = body_params(require_payload(payload, 'Template payload'))

        call('Failed to update template') do
          http_put(path, body)
        end
      end

      # Delete a template.
      #
      # @param template_id         [String]
      # @param account_id_override [String, nil]
      # @return [nil] always nil on success (the SDK discards the envelope body)
      # @raise [Assinafy::ApiError] 404 "Template não encontrado." when the template ID does not exist
      # @see DELETE /accounts/{account_id}/templates/{template_id}
      #
      # @example Delete a template
      #   client.templates.delete('template-id')
      #   # => nil
      #
      # @example Deleting an unknown template raises
      #   client.templates.delete('does-not-exist')
      #   # raises Assinafy::ApiError (status 404, message "Template não encontrado.")
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      def delete(template_id, account_id_override = nil)
        path = template_path(template_id, account_id_override)

        call_void('Failed to delete template') do
          http_delete(path)
        end
      end

      # Download a rendered template page image as raw bytes. The page IDs come
      # from the Template Page Objects on {#get} (each carries a `download_url`).
      #
      # @param template_id         [String]
      # @param page_id             [String]
      # @param account_id_override [String, nil]
      # @return [String] the raw image bytes (ASCII-8BIT/binary), not the JSON envelope
      # @raise [Assinafy::ApiError] 404 'Template "{id}" não encontrado.' when the template or page is unknown
      # @see GET /accounts/{account_id}/templates/{template_id}/pages/{page_id}/download
      #
      # @example Download a page image and write it to disk
      #   bytes = client.templates.download_page('template-id', 'template-page-id')
      #   # => "\x89PNG\r\n\x1A\n..." (raw binary String, encoding ASCII-8BIT)
      #   File.binwrite('page-1.png', bytes)
      #
      # @example Downloading an unknown page raises
      #   client.templates.download_page('bad-id', 'bad-page')
      #   # raises Assinafy::ApiError (status 404, message 'Template "{id}" não encontrado.')
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      def download_page(template_id, page_id, account_id_override = nil)
        path = template_path(template_id, account_id_override)
        pid  = require_id(page_id, 'Page ID')

        call_binary('Failed to download template page') do
          http_get("#{path}/pages/#{pid}/download")
        end
      end

      private

      def template_path(template_id, override)
        "accounts/#{account_id(override)}/templates/#{require_id(template_id, 'Template ID')}"
      end
    end
  end
end
