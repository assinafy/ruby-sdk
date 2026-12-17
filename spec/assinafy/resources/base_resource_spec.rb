# frozen_string_literal: true

RSpec.describe Assinafy::Resources::BaseResource do
  subject(:resource) { resource_class.new(connection) }

  let(:base_url) { 'https://api.assinafy.com.br/v1' }
  let(:connection) do
    build_test_connection(base_url).tap do |conn|
      conn.headers['Authorization'] = 'Bearer test-token'
    end
  end
  let(:resource_class) do
    Class.new(described_class) do
      def list
        call_list('List failed') { http_get('items') }
      end

      def array
        call_array('Array failed') { http_get('array') }
      end

      def binary
        call_binary('Download failed') { http_get('binary') }
      end

      def public_request
        call('Public request failed') { http_get('public', workspace_auth: false) }
      end

      def source(value)
        read_source(value)
      end

      def pdf(value)
        buffer, file_name = read_source(value)
        validate_document_source!(buffer, file_name)
      end

      def default_account
        account_id
      end
    end
  end

  describe 'response shape enforcement' do
    it 'accepts raw, nested, and enveloped Array list payloads' do
      responses = [
        json_response([{ 'id' => 1 }]),
        json_response({ 'data' => [{ 'id' => 2 }] }),
        api_envelope([{ 'id' => 3 }])
      ]
      stub_request(:get, "#{base_url}/items").to_return(*responses)

      expect([resource.list, resource.list, resource.list].map { |result| result[:data].first['id'] })
        .to eq([1, 2, 3])
    end

    it 'rejects malformed list payloads instead of treating them as empty' do
      [nil, 'not-a-list', { 'unexpected' => [] }].each do |body|
        stub_request(:get, "#{base_url}/items").to_return(json_response(body))

        expect { resource.list }.to raise_error(Assinafy::Error, /Array list payload/)
      end
    end

    it 'accepts only Array payloads for non-paginated collections' do
      stub_request(:get, "#{base_url}/array").to_return(api_envelope([{ 'id' => 1 }]))
      expect(resource.array).to eq([{ 'id' => 1 }])

      stub_request(:get, "#{base_url}/array").to_return(api_envelope({ 'id' => 1 }))
      expect { resource.array }.to raise_error(Assinafy::Error, /Array data payload/)
    end

    it 'accepts non-empty binary responses' do
      stub_request(:get, "#{base_url}/binary")
        .to_return(status: 200, body: '%PDF-1.7', headers: { 'Content-Type' => 'application/pdf' })

      expect(resource.binary).to eq('%PDF-1.7'.b)
      expect(resource.binary.encoding).to eq(Encoding::BINARY)
    end

    it 'rejects empty and textual success responses from binary endpoints' do
      responses = [
        { status: 200, body: '', headers: { 'Content-Type' => 'application/pdf' } },
        { status: 200, body: '<html>error</html>', headers: { 'Content-Type' => 'text/html' } },
        json_response({ 'status' => 200, 'data' => nil })
      ]
      stub_request(:get, "#{base_url}/binary").to_return(*responses)

      3.times do
        expect { resource.binary }.to raise_error(Assinafy::Error, /non-empty binary body/)
      end
    end
  end

  describe 'error mapping' do
    it 'preserves actionable refusal codes and structured field errors' do
      fields = [{ 'field' => 'value', 'code' => 'TooSmall', 'message' => 'value must be no less than 0.' }]
      body = { 'status' => 400, 'message' => fields.first['message'], 'errors' => fields }
      stub_request(:get, "#{base_url}/items").to_return(json_response(body, status: 400))

      expect { resource.list }.to raise_error(Assinafy::ApiError) { |error|
        expect(error.response_data['errors']).to eq(fields)
        expect(error.message).to eq(fields.first['message'])
      }

      body = { 'status' => 409, 'message' => 'The contract changed.', 'code' => 'ContractChanged' }
      stub_request(:get, "#{base_url}/items").to_return(json_response(body, status: 409))

      expect { resource.list }.to raise_error(
        an_instance_of(Assinafy::ApiError).and(having_attributes(status_code: 409, error_code: 'ContractChanged'))
      )
    end

    # The challenge is the only thing that tells "reconnect with this scope
    # added" apart from a 403 for another workspace or the user's role.
    it 'keeps the WWW-Authenticate challenge naming a missing OAuth scope' do
      challenge = 'Bearer error="insufficient_scope", scope="documents:write"'
      stub_request(:get, "#{base_url}/items").to_return(
        json_response({ 'status' => 403, 'message' => 'Forbidden' },
                      status: 403, headers: { 'WWW-Authenticate' => challenge })
      )

      expect { resource.list }.to raise_error(
        an_instance_of(Assinafy::ApiError).and(having_attributes(context: hash_including(www_authenticate: challenge)))
      )
    end

    it 'keeps the challenge when the error status is embedded in a 2xx envelope' do
      challenge = 'Bearer error="insufficient_scope", scope="documents:write"'
      stub_request(:get, "#{base_url}/items").to_return(
        json_response({ 'status' => 403, 'message' => 'Forbidden' }, headers: { 'WWW-Authenticate' => challenge })
      )

      expect { resource.list }.to raise_error(
        an_instance_of(Assinafy::ApiError).and(
          having_attributes(status_code: 403, context: hash_including(www_authenticate: challenge))
        )
      )
    end

    it 'exposes the rate-limit headers and Retry-After of a 429' do
      headers = { 'X-Rate-Limit-Limit' => '60', 'X-Rate-Limit-Remaining' => '0',
                  'X-Rate-Limit-Reset' => '42', 'Retry-After' => '42' }
      stub_request(:get, "#{base_url}/items")
        .to_return(json_response({ 'status' => 429, 'message' => 'Too Many Requests' }, status: 429, headers: headers))

      expect { resource.list }.to raise_error(Assinafy::ApiError) { |error|
        expect(error).to have_attributes(status_code: 429, retry_after: 42,
                                         rate_limit: { limit: 60, remaining: 0, reset: 42 })
      }
    end

    it 'leaves the rate-limit readers nil when the headers are absent' do
      stub_request(:get, "#{base_url}/items").to_return(json_response({ 'status' => 500 }, status: 500))

      expect { resource.list }.to raise_error(
        an_instance_of(Assinafy::ApiError).and(having_attributes(rate_limit: nil, retry_after: nil))
      )
    end

    # The API refuses TLS 1.0/1.1 during the handshake, before any HTTP status.
    it 'reports a TLS handshake failure as a NetworkError, not an API error' do
      stub_request(:get, "#{base_url}/items").to_raise(OpenSSL::SSL::SSLError.new('unsupported protocol'))

      expect { resource.list }.to raise_error(Assinafy::NetworkError, /unsupported protocol/)
    end
  end

  describe 'request authentication' do
    it 'restores the SDK User-Agent before every resource request' do
      stub_request(:get, "#{base_url}/array")
        .with(headers: { 'User-Agent' => Assinafy::USER_AGENT })
        .to_return(api_envelope([]))
      resource
      connection.headers['User-Agent'] = 'custom-agent'

      expect(resource.array).to eq([])
    end

    it 'removes inherited workspace credentials from public requests' do
      request = stub_request(:get, "#{base_url}/public")
                .with { |req| !req.headers.key?('X-Api-Key') && !req.headers.key?('Authorization') }
                .to_return(api_envelope({ 'ok' => true }))

      expect(resource.public_request['ok']).to be true
      expect(request).to have_been_requested
    end
  end

  describe 'configuration snapshots' do
    it 'does not retain a caller-mutable account ID String' do
      account = String.new('account-original')
      configured = resource_class.new(connection, account)
      account.replace('account-changed')

      expect(configured.default_account).to eq('account-original')
    end
  end

  describe 'unexpected failures' do
    it 'wraps other Faraday errors and lets programming errors propagate unchanged' do
      stub_request(:get, "#{base_url}/items").to_raise(Faraday::ParsingError.new('bad body'))
      expect { resource.list }.to raise_error(Assinafy::Error, /bad body/) { |error|
        expect(error.context).to include(cause: 'Faraday::ParsingError')
      }

      stub_request(:get, "#{base_url}/items").to_raise(NoMethodError.new('defect'))
      expect { resource.list }.to raise_error(NoMethodError, 'defect')
    end
  end

  describe 'upload source validation' do
    it 'reads a file path and keeps the supplied upload name' do
      source = resource.source(file_path: __FILE__, file_name: 'upload.txt')
      expect(source).to eq([File.binread(__FILE__), 'upload.txt'])
    end

    it 'accepts String PDF bytes with a safe file name' do
      expect(resource.pdf(buffer: "prefix\n%PDF-1.7\n", file_name: 'contract.pdf')).to be_nil
    end

    it 'rejects non-String and empty buffers' do
      expect { resource.source(buffer: 123, file_name: 'file.pdf') }
        .to raise_error(Assinafy::ValidationError, /String/)
      expect { resource.source(buffer: '', file_name: 'file.pdf') }
        .to raise_error(Assinafy::ValidationError, /empty/)
    end

    it 'rejects blank, path-like, and control-character file names' do
      ['', '../file.pdf', "file\r\n.pdf"].each do |file_name|
        expect { resource.source(buffer: 'bytes', file_name: file_name) }
          .to raise_error(Assinafy::ValidationError)
      end
    end

    it 'rejects non-PDF content even when the extension is pdf' do
      expect { resource.pdf(buffer: 'plain text', file_name: 'file.pdf') }
        .to raise_error(Assinafy::ValidationError, /content is not a PDF/)
    end
  end
end
