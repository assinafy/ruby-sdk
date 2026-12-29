# frozen_string_literal: true

module Assinafy
  module Resources
    # Shared plumbing for every resource: a Faraday connection, an optional
    # default account ID, parameter normalisation, response-envelope handling,
    # pagination header parsing, and a single `request`/`call` pipeline that
    # wraps Faraday and Assinafy errors into the SDK's own error hierarchy.
    class BaseResource
      include Validation

      MAX_UPLOAD_BYTES = 25 * 1024 * 1024
      STATS_GRANULARITIES = %w[monthly daily].freeze
      AUTH_HEADERS = %w[X-Api-Key Authorization].freeze
      PAGINATION_HEADERS = {
        current_page: 'x-pagination-current-page',
        per_page:     'x-pagination-per-page',
        total:        'x-pagination-total-count',
        last_page:    'x-pagination-page-count'
      }.freeze
      RATE_LIMIT_HEADERS = {
        limit:     'x-rate-limit-limit',
        remaining: 'x-rate-limit-remaining',
        reset:     'x-rate-limit-reset'
      }.freeze

      # @param connection         [Faraday::Connection]
      # @param default_account_id [String, nil] used by `account_id` when no override is passed
      # @param logger             [Logger, nil]
      def initialize(connection, default_account_id = nil, logger = nil)
        @connection = connection
        @default_account_id = default_account_id.is_a?(String) ? default_account_id.dup.freeze : default_account_id
        @logger             = logger || NullLogger.new
      end

      protected

      def account_id(explicit = nil)
        require_id(explicit.nil? ? @default_account_id : explicit, 'Account ID')
      end

      def require_preferences(value, allowed, name = 'Notification preferences')
        preferences = require_payload(value, name)
        raise ValidationError.new("#{name} must not be empty") if preferences.empty?

        preferences.each do |code, enabled|
          unless allowed.include?(code.to_s)
            raise ValidationError.new("Unknown notification preference: #{code}")
          end

          require_boolean(enabled, "Notification preference #{code}")
        end
        preferences
      end

      def move_to_team(path, team_id)
        require_id(team_id, 'Team ID') unless team_id.nil?
        call('Failed to move team contents') { http_put(path, { team_id: team_id }) }
      end

      def require_signer_access_code(value)
        require_string(value, 'Signer access code')
      end

      def query_params(params)
        Utils.query_params(params)
      end

      def document_filters(params, name = 'Document query parameters')
        query = require_payload(params, name).transform_keys(&:to_s)
        require_string(query['envelope_id'], 'Envelope ID') unless query['envelope_id'].nil?
        require_one_of(query['method'], AssignmentResource::METHODS, 'method') unless query['method'].nil?
        %w[status tags].each do |key|
          values = query[key]
          next unless values.is_a?(Array)

          values.each { |value| require_string(value, key) }
          query[key] = values.join(',')
        end
        query
      end

      def stats_params(granularity, month)
        unless granularity.nil? || STATS_GRANULARITIES.include?(granularity)
          raise ValidationError.new('granularity must be monthly or daily')
        end
        if granularity == 'daily' && month.nil?
          raise ValidationError.new('month is required when granularity is daily')
        end
        unless month.nil? || (month.is_a?(String) && month.match?(/\A\d{4}-(0[1-9]|1[0-2])\z/))
          raise ValidationError.new('month must be YYYY-MM')
        end

        query_params(granularity: granularity, month: month)
      end

      def body_params(params)
        Utils.body_params(params)
      end

      # {Utils.body_params} drops every nil; `keys` names the fields the API
      # clears with JSON null, whose explicit nil must reach the wire.
      def nullable_body(params, keys)
        body = body_params(params)
        params.each { |key, value| body[key.to_s] = nil if value.nil? && keys.include?(key.to_s) }
        body
      end

      # Normalise an upload source into `[buffer, file_name]`. Shared by every
      # multipart upload endpoint (document upload, template create, account
      # logo). Accepts a path String, or a Hash with `:file_path` (path) **or**
      # `:buffer` + `:file_name` (raw bytes).
      #
      # @param source [String, Hash]
      # @param max_bytes [Integer, nil] read at most one byte beyond this limit
      # @return [Array(String, String)] `[buffer, file_name]`
      # @raise [ValidationError] on an unusable source
      def read_source(source, max_bytes: nil)
        buffer, file_name =
          case source
          when String
            [read_file(source, max_bytes), File.basename(source)]
          when Hash
            if source.key?(:buffer)
              raise ValidationError.new('file_name is required when uploading a buffer') unless source[:file_name]

              [source[:buffer], source[:file_name]]
            elsif source[:file_path]
              [read_file(source[:file_path], max_bytes), source[:file_name] || File.basename(source[:file_path])]
            else
              raise ValidationError.new('Invalid upload source: provide :file_path or :buffer')
            end
          else
            raise ValidationError.new('Invalid upload source: provide a path String or a Hash with :file_path/:buffer')
          end

        validate_upload_source!(buffer, file_name)
        [buffer, file_name]
      rescue SystemCallError, ArgumentError, TypeError => e
        raise ValidationError.new("Unable to read upload source: #{e.message}", { cause: e.class.name })
      end

      def read_file(path, max_bytes)
        return File.binread(path) unless max_bytes

        File.binread(path, max_bytes + 1)
      end

      # Wrap raw bytes in a Faraday::FilePart for a multipart request body.
      #
      # @param buffer       [String] raw file bytes
      # @param file_name    [String]
      # @param content_type [String] MIME type (defaults to sniffing the extension)
      # @return [Faraday::FilePart]
      def file_part(buffer, file_name, content_type = nil)
        Faraday::FilePart.new(StringIO.new(buffer), content_type || mime_type_for(file_name), file_name)
      end

      # Only a PDF is checked for its header; the other accepted formats are
      # converted by the API, which is the authority on their structure.
      def validate_document_source!(buffer, file_name, extensions = %w[.pdf])
        extension = File.extname(file_name).downcase
        unless extensions.include?(extension)
          names = extensions.map { |ext| ext.delete('.').upcase }.join(', ')
          raise ValidationError.new("Only #{names} files are supported", { file_name: file_name })
        end

        if buffer.bytesize > MAX_UPLOAD_BYTES
          raise ValidationError.new(
            "File size exceeds maximum allowed (#{MAX_UPLOAD_BYTES / (1024 * 1024)}MB)",
            { file_size: buffer.bytesize, max_size: MAX_UPLOAD_BYTES }
          )
        end

        return if extension != '.pdf' || buffer.byteslice(0, 1024).to_s.include?('%PDF-')

        raise ValidationError.new('File content is not a PDF', { file_name: file_name })
      end

      def mime_type_for(file_name)
        case File.extname(file_name.to_s).downcase
        when '.pdf'         then 'application/pdf'
        when '.doc'         then 'application/msword'
        when '.docx'        then 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
        when '.odt'         then 'application/vnd.oasis.opendocument.text'
        when '.png'         then 'image/png'
        when '.jpg', '.jpeg' then 'image/jpeg'
        when '.gif'         then 'image/gif'
        when '.webp'        then 'image/webp'
        when '.svg'         then 'image/svg+xml'
        else 'application/octet-stream'
        end
      end

      def http_get(path, params = {}, workspace_auth: true)
        send_request(:get, path, nil, params, workspace_auth)
      end

      def http_post(path, body = nil, params = {}, workspace_auth: true, headers: {})
        send_request(:post, path, body, params, workspace_auth, headers)
      end

      def http_put(path, body = nil, params = {}, workspace_auth: true)
        send_request(:put, path, body, params, workspace_auth)
      end

      def http_patch(path, body = nil, params = {}, workspace_auth: true)
        send_request(:patch, path, body, params, workspace_auth)
      end

      def http_delete(path, params = {}, body: nil, workspace_auth: true)
        send_request(:delete, path, body, params, workspace_auth)
      end

      # RFC 6749 §4.1.3/§6 and RFC 7009 §2.1 define token and revocation
      # requests as form posts. The connection's JSON and multipart middleware
      # leave a pre-encoded String body alone.
      def http_post_form(path, form, workspace_auth: true)
        headers = { 'Content-Type' => 'application/x-www-form-urlencoded' }
        http_post(path, URI.encode_www_form(form), workspace_auth: workspace_auth, headers: headers)
      end

      def idempotency_headers(key)
        return {} if key.nil?

        require_string(key, 'Idempotency key')
        raise ValidationError.new('Idempotency key contains invalid characters') if key.match?(/[\r\n]/)

        { 'Idempotency-Key' => key }
      end

      # Merges braceless keywords into a creation payload and moves the retry key to its header.
      # @return [Array(Hash, Hash)] the body fields and the request headers
      def creation_request(payload, options, name = 'Payload')
        if !require_payload(payload, name).empty? && options.keys.any? { |key| key != :idempotency_key }
          raise ValidationError.new("#{name} fields and the workspace override cannot be mixed with keywords")
        end

        # Merging into a new Hash drops a payload's default value, which must never act as a key.
        params  = {}.merge(payload, options)
        headers = idempotency_headers(params.fetch(:idempotency_key, params['idempotency_key']))
        [params.except(:idempotency_key, 'idempotency_key'), headers]
      end

      def expansions(value, allowed)
        return nil if value.nil?

        values = value.is_a?(String) ? value.split(',', -1) : value
        unless values.is_a?(Array) && !values.empty? && (values - allowed).empty?
          raise ValidationError.new("expand must contain only: #{allowed.join(', ')}")
        end

        values.join(',')
      end

      def signing_query(code, scrolled_to_end)
        require_boolean(scrolled_to_end, 'scrolled_to_end') unless scrolled_to_end.nil?
        { signer_access_code: require_signer_access_code(code), scrolled_to_end: scrolled_to_end }
      end

      def prepare_request(request, params, workspace_auth:)
        request.headers['User-Agent'] = USER_AGENT
        request.params.update(query_params(params))
        AUTH_HEADERS.each { |header| request.headers.delete(header) } unless workspace_auth
      end

      def call(label)
        unwrap(request(label) { yield })
      end

      # `error_code` narrows "absent" to one refusal code, for routes whose
      # other 404s mean the parent resource itself is missing.
      def call_optional(label, error_code: nil)
        call(label) { yield }
      rescue ApiError => e
        raise unless e.status_code == 404 && (error_code.nil? || e.error_code == error_code)

        nil
      end

      def call_void(label)
        call(label) { yield }
        nil
      end

      def call_binary(label)
        response = request(label) { yield }
        body = response.body
        body = unwrap(response) if body.is_a?(Hash)
        content_type = response.headers&.[]('content-type').to_s.downcase

        if body.is_a?(String) && !body.empty? && !textual_content_type?(content_type)
          return body.b
        end

        raise unexpected_response(label, 'a non-empty binary body', response, body)
      end

      def call_array(label)
        response = request(label) { yield }
        body = unwrap(response)
        return body if body.is_a?(Array)

        raise unexpected_response(label, 'an Array data payload', response, body)
      end

      def call_list(label)
        response = request(label) { yield }
        body     = unwrap(response)
        result   = { data: extract_list_data(body, label, response) }
        meta     = parse_pagination_meta(response.headers)
        result[:meta] = meta if meta
        result
      end

      private

      def send_request(method, path, body, params, workspace_auth, headers = {})
        @connection.run_request(method, path, nil, nil) do |request|
          request.headers.update(headers)
          prepare_request(request, params, workspace_auth: workspace_auth)
          request.body = body unless body.nil?
        end
      end

      # Only transport-layer failures are wrapped; anything else is a defect
      # that must surface as itself rather than as an SDK error.
      def request(label)
        response = yield
        check_status!(response)
        response
      rescue Faraday::ConnectionFailed, Faraday::TimeoutError, Faraday::SSLError => e
        raise NetworkError.new("#{label}: #{e.message}", { cause: e.class.name })
      rescue Faraday::Error => e
        raise Assinafy::Error.new("#{label}: #{e.message}", { cause: e.class.name })
      end

      # On a `403` the `WWW-Authenticate` challenge names the scope an OAuth
      # token is missing, which tells "reconnect with more scope" apart from
      # "wrong workspace or role", so it travels with the error, as do the
      # rate-limit headers a `429` needs for backing off.
      def check_status!(response)
        return if (200..299).cover?(response.status)

        raise with_response_headers(error_class.from_response(response.status, response.body), response)
      end

      # A 2xx envelope can still carry an error status, with the same headers.
      def unwrap(response)
        Utils.handle_assinafy_response(response.body)
      rescue ApiError => e
        raise with_response_headers(e, response)
      end

      def with_response_headers(error, response)
        headers = response.headers || {}
        challenge = headers['www-authenticate']
        error.context[:www_authenticate] = challenge if challenge
        rate_limit = RATE_LIMIT_HEADERS.filter_map do |key, header|
          value = Integer(headers[header], exception: false)
          [key, value] if value
        end.to_h
        error.context[:rate_limit] = rate_limit unless rate_limit.empty?
        retry_after = Integer(headers['retry-after'], exception: false)
        error.context[:retry_after] = retry_after if retry_after
        error
      end

      def error_class
        ApiError
      end

      def extract_list_data(body, label, response)
        data = body.is_a?(Hash) && body.key?('data') ? body['data'] : body
        return data if data.is_a?(Array)

        raise unexpected_response(label, 'an Array list payload', response, data)
      end

      def validate_upload_source!(buffer, file_name)
        raise ValidationError.new('File buffer must be a String') unless buffer.is_a?(String)
        raise ValidationError.new('File buffer is empty') if buffer.empty?

        unless file_name.is_a?(String) && !file_name.strip.empty?
          raise ValidationError.new('File name must be a non-empty String')
        end

        return unless file_name.match?(%r{[\x00-\x1f\x7f\\/]})

        raise ValidationError.new('File name contains invalid characters', { file_name: file_name })
      end

      def textual_content_type?(content_type)
        content_type.start_with?('text/') || content_type.match?(%r{\Aapplication/(?:[^;]+\+)?json\b})
      end

      def unexpected_response(label, expected, response, body)
        Assinafy::Error.new(
          "#{label}: expected #{expected}",
          {
            status_code:  response.status,
            content_type: response.headers&.[]('content-type'),
            body_class:   body.class.name,
            body_bytes:   body.is_a?(String) ? body.bytesize : nil
          }
        )
      end

      def parse_pagination_meta(headers)
        return nil unless headers

        meta = PAGINATION_HEADERS.each_with_object({}) do |(key, header), acc|
          value = Integer(headers[header], exception: false)
          acc[key] = value if value
        end
        meta.empty? ? nil : meta
      end
    end
  end
end
