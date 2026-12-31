# frozen_string_literal: true

module Assinafy
  module Resources
    # Field definitions (reusable input fields) and per-value validation.
    #
    # See https://api.assinafy.com.br/v1/docs#field-definition for the
    # documentation of these endpoints.
    class FieldResource < BaseResource
      # Default for `signer_access_code:`, telling an omitted keyword (workspace credentials)
      # apart from an explicit nil (rejected).
      WORKSPACE = Object.new.freeze
      private_constant :WORKSPACE

      # Create a field definition.
      #
      # @param payload [Hash]
      # @option payload [String]  :type        required — e.g. `text`, `cpf`, `email` — see {#types}
      # @option payload [String]  :name        required — display label
      # @option payload [String, nil] :regex   optional pattern checked on `text`, `personName` and
      #   `companyName` values; it must compile whatever the type. nil is sent as null
      # @option payload [Boolean] :is_required default `true`
      # @option payload [Boolean] :is_active default `true`
      # @option payload [Array<String>] :choices 2–20 distinct options for a choice field
      # @option payload [String, nil] :display menu (default) or radio
      # @param account_id_override [String, nil]
      # @param options [Hash] the same fields as keywords
      # @option options [String] :idempotency_key sent as the Idempotency-Key header; reuse it after a lost
      #   response to get the field created by the first request instead of a second one
      # @return [Hash] the created field definition (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /accounts/{accountId}/fields
      # @example Create a text field
      #   field = client.fields.create(type: 'text', name: 'customer-reference')
      #
      #   # Request body the SDK sends:
      #   #   { "type": "text", "name": "customer-reference" }
      #
      #   # => {
      #   #   "resource"       => "field_definition",
      #   #   "id"             => "field-id",
      #   #   "name"           => "customer-reference",
      #   #   "type"           => "text",
      #   #   "regex"          => nil,
      #   #   "is_pre_defined" => false,
      #   #   "is_active"      => true,
      #   #   "is_required"    => true,
      #   #   "is_standard"    => false,
      #   #   "is_read_only"   => false,
      #   #   "is_visible"     => true
      #   # }
      def create(payload = {}, account_id_override = nil, **options)
        params, headers = creation_request(payload, options)
        acc_id = account_id(account_id_override)
        body   = field_payload(params, creating: true)

        call('Failed to create field definition') do
          http_post("accounts/#{acc_id}/fields", body, headers: headers)
        end
      end

      # List field definitions.
      #
      # NOTE: this endpoint does not send pagination headers, so `meta` is always
      # `nil` here (unlike other list endpoints which return a pagination Hash).
      #
      # @param params [Hash] `include_inactive`, `include_standard`
      # @param account_id_override [String, nil]
      # @return [Hash{Symbol=>Array,nil}] `{ data: [...] }` (`meta` is omitted: no pagination headers)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{accountId}/fields
      # @example List including inactive fields
      #   result = client.fields.list(include_inactive: true)
      #
      #   # => {
      #   #   data: [
      #   #     {
      #   #       "id"             => "field-id",
      #   #       "name"           => "Nome",
      #   #       "type"           => "personName",
      #   #       "regex"          => nil,
      #   #       "is_pre_defined" => true,
      #   #       "is_active"      => true,
      #   #       "is_required"    => false,
      #   #       "is_standard"    => false,
      #   #       "is_read_only"   => false,
      #   #       "is_visible"     => true
      #   #     }
      #   #     # ... (one Hash per field definition)
      #   #   ],
      #   # }
      def list(params = {}, account_id_override = nil)
        acc_id = account_id(account_id_override)

        call_list('Failed to list field definitions') do
          http_get("accounts/#{acc_id}/fields", params)
        end
      end

      # Fetch a field definition by ID.
      #
      # @param field_id            [String]
      # @param account_id_override [String, nil]
      # @return [Hash] the field definition (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /accounts/{accountId}/fields/{field_id}
      # @example Fetch one field definition
      #   field = client.fields.get('field-id')
      #
      #   # => {
      #   #   "resource"       => "field_definition",
      #   #   "id"             => "field-id",
      #   #   "name"           => "customer-reference",
      #   #   "type"           => "text",
      #   #   "regex"          => nil,
      #   #   "is_pre_defined" => false,
      #   #   "is_active"      => true,
      #   #   "is_required"    => true,
      #   #   "is_standard"    => false,
      #   #   "is_read_only"   => false,
      #   #   "is_visible"     => true
      #   # }
      def get(field_id, account_id_override = nil)
        acc_id = account_id(account_id_override)
        fid    = require_id(field_id, 'Field ID')

        call('Failed to fetch field definition') do
          http_get("accounts/#{acc_id}/fields/#{fid}")
        end
      end

      # Update selected properties. Existing assignment items retain their original choices.
      # A placed field cannot switch into or out of the checkbox or choice types.
      #
      # @param field_id            [String]
      # @param payload             [Hash]
      # @option payload [String]  :name      display label
      # @option payload [String] :type field type from {#types}
      # @option payload [Boolean] :is_required a required checkbox must be checked
      # @option payload [Array<String>] :choices replacement options for future assignments
      # @option payload [String, nil] :display radio or menu, nil resets to menu
      # @option payload [String, nil] :regex pattern checked on `text`, `personName` and `companyName` values;
      #   nil clears it
      # @option payload [Boolean] :is_active enable/disable the field
      # @param account_id_override [String, nil]
      # @return [Hash] the updated field definition (envelope `data` unwrapped)
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see PUT /accounts/{account_id}/fields/{field_id}
      # @example Rename a field definition
      #   field = client.fields.update('field-id', name: 'New Field Name')
      #
      #   # Request body the SDK sends:
      #   #   { "name": "New Field Name" }
      #
      #   # => {
      #   #   "resource"       => "field_definition",
      #   #   "id"             => "field-id",
      #   #   "name"           => "New Field Name",
      #   #   "type"           => "text",
      #   #   "regex"          => nil,
      #   #   "is_pre_defined" => false,
      #   #   "is_active"      => true,
      #   #   "is_required"    => true,
      #   #   "is_standard"    => false,
      #   #   "is_read_only"   => false,
      #   #   "is_visible"     => true
      #   # }
      def update(field_id, payload, account_id_override = nil)
        acc_id = account_id(account_id_override)
        fid    = require_id(field_id, 'Field ID')
        body   = field_payload(payload, creating: false)

        call('Failed to update field definition') do
          http_put("accounts/#{acc_id}/fields/#{fid}", body)
        end
      end

      # Delete a field definition. Fields used by any document cannot be deleted.
      #
      # @param field_id            [String]
      # @param account_id_override [String, nil]
      # @return [nil] the API returns `data: []`; the SDK normalizes this to `nil`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see DELETE /accounts/{account_id}/fields/{field_id}
      # @example Delete a field definition
      #   client.fields.delete('field-id')
      #   # => nil
      def delete(field_id, account_id_override = nil)
        acc_id = account_id(account_id_override)
        fid    = require_id(field_id, 'Field ID')

        call_void('Failed to delete field definition') do
          http_delete("accounts/#{acc_id}/fields/#{fid}")
        end
      end

      # Validate a single value against a field definition, preserving nil as JSON null.
      #
      # Workspace authorization is used when `signer_access_code:` is omitted.
      # When the keyword is given it must be a non-blank code, and
      # only the code is sent (never the workspace credentials).
      #
      # @param field_id             [String]
      # @param value                [Object]
      # @param account_id_override  [String, nil]
      # @param signer_access_code   [String] optional keyword; nil or blank raises
      # @return [Hash{String=>Object}] `{ "type" =>, "success" =>, "error_message" => }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /accounts/{accountId}/fields/{field_id}/validate
      # @example Validate a value (workspace auth)
      #   result = client.fields.validate('field-id', 'Some text')
      #
      #   # Request body the SDK sends:
      #   #   { "value": "Some text" }
      #
      #   # => { "type" => "text", "success" => true, "error_message" => "" }
      #
      # @example Validate as a signer (signer-access-code auth, sent as a query param)
      #   client.fields.validate('field-id', 'Some text', signer_access_code: 'signer-access-code')
      #   # => { "type" => "text", "success" => true, "error_message" => "" }
      def validate(field_id, value, account_id_override = nil, signer_access_code: WORKSPACE)
        acc_id      = account_id(account_id_override)
        fid         = require_id(field_id, 'Field ID')

        access_code = field_access_code(signer_access_code)

        call('Failed to validate field value') do
          http_post("accounts/#{acc_id}/fields/#{fid}/validate", { 'value' => value },
                    { signer_access_code: access_code }, workspace_auth: access_code.nil?)
        end
      end

      # Validate many `{ field_id:, value: }` pairs in a single call. Explicit nil values remain JSON null.
      #
      # As with {#validate}, omitting `signer_access_code:` uses the workspace
      # credentials; giving it requires a non-blank code and sends only the code.
      #
      # @param values               [Array<Hash>]
      # @param account_id_override  [String, nil]
      # @param signer_access_code   [String] optional keyword; nil or blank raises
      # @return [Array<Hash>] one validation Hash per input, each carrying its `field_id`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see POST /accounts/{accountId}/fields/validate-multiple
      # @example Validate several values at once
      #   results = client.fields.validate_multiple([
      #     { field_id: 'field-id-1', value: '1111111111111' },
      #     { field_id: 'field-id-2', value: 'user@example.com' }
      #   ])
      #
      #   # Request body the SDK sends (an array, not an object):
      #   #   [
      #   #     { "field_id": "field-id-1", "value": "1111111111111" },
      #   #     { "field_id": "field-id-2", "value": "user@example.com" }
      #   #   ]
      #
      #   # => [
      #   #   { "field_id" => "field-id-1", "type" => "cpf",
      #   #     "success" => false, "error_message" => "Invalid CPF." },
      #   #   { "field_id" => "field-id-2", "type" => "email",
      #   #     "success" => true, "error_message" => "" }
      #   # ]
      def validate_multiple(values, account_id_override = nil, signer_access_code: WORKSPACE)
        acc_id      = account_id(account_id_override)
        list        = require_array(values, 'Field values')
        access_code = field_access_code(signer_access_code)

        call_array('Failed to validate field values') do
          http_post("accounts/#{acc_id}/fields/validate-multiple",
                    list.map { |item| field_value_payload(item) },
                    { signer_access_code: access_code }, workspace_auth: access_code.nil?)
        end
      end

      # List the catalog of supported field types.
      #
      # @return [Array<Hash{String=>String}>] each entry is `{ "type" =>, "name" => }`
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /field-types
      # @example List supported field types
      #   types = client.fields.types
      #
      #   # => [
      #   #   { "type" => "personName",  "name" => "Nome" },
      #   #   { "type" => "cpf",         "name" => "CPF" },
      #   #   { "type" => "phoneNumber", "name" => "Número de Telefone" },
      #   #   { "type" => "postalCode",  "name" => "CEP" },
      #   #   { "type" => "email",       "name" => "E-mail" },
      #   #   { "type" => "cnpj",        "name" => "CNPJ" },
      #   #   { "type" => "companyName", "name" => "Nome da empresa" },
      #   #   { "type" => "email",       "name" => "E-mail" }, # the live catalog lists "email" twice
      #   #   { "type" => "text",        "name" => "Texto" },
      #   #   { "type" => "number",      "name" => "Número" },
      #   #   { "type" => "date",        "name" => "Data" }
      #   # ]
      def types
        call_array('Failed to list field types') do
          http_get('field-types')
        end
      end

      private

      def field_payload(payload, creating:)
        body = nullable_body(require_payload(payload), %w[regex display])
        require_string(body['name'], 'Field name', max_length: 255) if creating || body.key?('name')
        require_string(body['type'], 'Field type') if creating || body.key?('type')
        require_string(body['regex'], 'Field regex', max_length: 255) unless body['regex'].nil?
        %w[is_required is_active].each { |key| require_boolean(body[key], key) if body.key?(key) }
        validate_choice_field!(body, creating) if body.fetch('type', 'choice') == 'choice'
        body
      end

      def validate_choice_field!(body, creating)
        require_one_of(body['display'], %w[menu radio], 'display') unless body['display'].nil?
        return unless creating || body.key?('choices')

        choices = body['choices']
        unless choices.is_a?(Array) && choices.size.between?(2, 20) && choices.uniq == choices
          raise ValidationError.new('choices must contain 2 to 20 distinct options')
        end

        choices.each do |choice|
          require_string(choice, 'Choice', max_length: 100)
          if choice != choice.strip || choice.match?(/[[:cntrl:]<>]|&(?:[a-z][a-z0-9]*|#\d+|#x[0-9a-f]+);/i)
            raise ValidationError.new('Choices must be plain text without surrounding whitespace')
          end

          # The certificate prints option labels in Windows-1252.
          choice.encode('Windows-1252')
        end
      rescue EncodingError
        raise ValidationError.new('Choices must be representable in Windows-1252')
      end

      def field_access_code(signer_access_code)
        signer_access_code.equal?(WORKSPACE) ? nil : require_signer_access_code(signer_access_code)
      end

      def field_value_payload(item)
        payload = require_payload(item, 'Field value')
        field_id = payload.key?(:field_id) ? payload[:field_id] : payload['field_id']
        value_key = payload.key?(:value) ? :value : 'value'

        require_id(field_id, 'Field ID')
        unless payload.key?(value_key)
          raise ValidationError.new('Field value is required')
        end

        body_params(payload).merge('value' => payload[value_key])
      end
    end
  end
end
