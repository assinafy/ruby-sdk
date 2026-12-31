# frozen_string_literal: true

RSpec.describe Assinafy::Resources::AccountResource do
  let(:base_url)   { 'https://api.assinafy.com.br/v1' }
  let(:connection) { build_test_connection(base_url) }
  let(:resource)   { described_class.new(connection, 'acc') }

  describe '#list' do
    it 'GETs /accounts and returns { data:, meta: }' do
      stub_request(:get, "#{base_url}/accounts")
        .to_return(api_envelope([{ 'id' => 'acc', 'name' => 'MT', 'roles' => ['owner'] }]))

      result = resource.list
      expect(result[:data].first['id']).to eq('acc')
      expect(result[:meta]).to be_nil
    end
  end

  describe '#create' do
    it 'POSTs a name and returns the created account' do
      stub_request(:post, "#{base_url}/accounts")
        .with(body: hash_including('name' => 'Acme Inc.'))
        .to_return(api_envelope({ 'id' => 'new', 'name' => 'Acme Inc.' }))

      result = resource.create(name: 'Acme Inc.')
      expect(result['id']).to eq('new')
    end

    it 'raises when name is blank' do
      expect { resource.create(notification_sender_type: 'User') }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe '#get' do
    it 'GETs /accounts/{id} using the default account' do
      stub_request(:get, "#{base_url}/accounts/acc")
        .to_return(api_envelope({ 'id' => 'acc', 'name' => 'MT' }))

      expect(resource.get['id']).to eq('acc')
    end

    it 'rejects a blank account ID' do
      expect { described_class.new(connection, '').get }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe '#update' do
    it 'preserves a false MFA policy and refuses text flags' do
      stub_request(:put, "#{base_url}/accounts/acc").with(body: { require_mfa: false })
                                                    .to_return(api_envelope({ 'require_mfa' => false }))
      expect(resource.update(require_mfa: false)).to eq('require_mfa' => false)
      expect { resource.update(require_mfa: 'false') }.to raise_error(Assinafy::ValidationError)
    end

    it 'PUTs the account payload' do
      stub_request(:put, "#{base_url}/accounts/acc")
        .with(body: hash_including('name' => 'Renamed'))
        .to_return(api_envelope({ 'id' => 'acc', 'name' => 'Renamed' }))

      expect(resource.update(name: 'Renamed')['name']).to eq('Renamed')
    end

    it 'rejects a payload that changes nothing before the network' do
      [{}, { name: nil }].each do |payload|
        expect { resource.update(payload) }.to raise_error(Assinafy::ValidationError, /at least one field/)
      end
      expect(a_request(:put, "#{base_url}/accounts/acc")).not_to have_been_made
    end
  end

  describe '#delete' do
    it 'rejects non-boolean force values' do
      expect { resource.delete(force: 'false') }.to raise_error(Assinafy::ValidationError)
    end

    it 'rejects an explicit invalid account override instead of using the default' do
      expect { resource.delete(account_id_override: false) }.to raise_error(Assinafy::ValidationError)
      expect(a_request(:delete, %r{/accounts/})).not_to have_been_made
    end

    it 'DELETEs with a force flag in the body and returns nil' do
      stub_request(:delete, "#{base_url}/accounts/xyz")
        .with(body: hash_including('force' => true))
        .to_return(api_envelope([]))

      expect(resource.delete(force: true, account_id_override: 'xyz')).to be_nil
      expect(
        a_request(:delete, "#{base_url}/accounts/xyz").with(body: hash_including('force' => true))
      ).to have_been_made
    end

    it 'raises when a successful HTTP response contains an error envelope' do
      stub_request(:delete, "#{base_url}/accounts/xyz")
        .to_return(json_response({ 'status' => 409, 'data' => nil, 'message' => 'Account is in use' }))

      expect { resource.delete(account_id_override: 'xyz') }
        .to raise_error(Assinafy::ApiError) { |error| expect(error.status_code).to eq(409) }
    end
  end

  describe '#theme' do
    it 'GETs /accounts/{id}/theme' do
      stub_request(:get, "#{base_url}/accounts/acc/theme")
        .to_return(api_envelope({ 'account_name' => 'MT', 'primary_color' => '2072b9' }))

      expect(resource.theme['account_name']).to eq('MT')
    end
  end

  describe '#stats' do
    it 'GETs /accounts/{id}/stats with granularity/month query params' do
      stub_request(:get, "#{base_url}/accounts/acc/stats")
        .with(query: { 'granularity' => 'monthly', 'month' => '2026-06' })
        .to_return(api_envelope([{ 'period' => '2026-06' }]))

      result = resource.stats(granularity: 'monthly', month: '2026-06')
      expect(result.first['period']).to eq('2026-06')
    end

    it 'rejects a malformed successful response' do
      stub_request(:get, "#{base_url}/accounts/acc/stats")
        .to_return(api_envelope({ 'period' => '2026-06' }))

      expect { resource.stats }.to raise_error(Assinafy::Error, /Array data payload/)
    end
  end

  describe '#download_logo' do
    it 'returns the raw logo bytes' do
      stub_request(:get, "#{base_url}/accounts/acc/logo")
        .to_return(status: 200, body: "\x89PNG binary", headers: { 'Content-Type' => 'image/png' })

      bytes = resource.download_logo
      expect(bytes).to include('PNG')
      expect(bytes.encoding).to eq(Encoding::ASCII_8BIT)
    end
  end

  describe '#upload_logo' do
    it 'sets the part content type from the file extension' do
      { jpg: 'image/jpeg', gif: 'image/gif', webp: 'image/webp', svg: 'image/svg+xml',
        bin: 'application/octet-stream' }.each do |extension, mime|
        stub_request(:post, "#{base_url}/accounts/acc/logo")
          .with { |request| request.body.include?("Content-Type: #{mime}") }
          .to_return(api_envelope({ 'mime_type' => mime }))
        expect(resource.upload_logo(buffer: 'bytes', file_name: "logo.#{extension}")['mime_type']).to eq(mime)
      end
    end

    it 'POSTs the logo as multipart/form-data' do
      stub_request(:post, "#{base_url}/accounts/acc/logo")
        .to_return(api_envelope({ 'mime_type' => 'image/png', 'version' => 1 }))

      result = resource.upload_logo(buffer: 'binary', file_name: 'logo.png')
      expect(result['mime_type']).to eq('image/png')
      expect(
        a_request(:post, "#{base_url}/accounts/acc/logo")
          .with(headers: { 'Content-Type' => %r{\Amultipart/form-data} })
      ).to have_been_made
    end
  end

  describe '#delete_logo' do
    it 'DELETEs the logo and returns nil' do
      stub_request(:delete, "#{base_url}/accounts/acc/logo").to_return(api_envelope([]))

      expect(resource.delete_logo).to be_nil
    end
  end

  describe 'payload validation' do
    it 'rejects non-string names and unknown sender types before a request' do
      expect { resource.create(name: 123) }.to raise_error(Assinafy::ValidationError)
      expect { resource.update(notification_sender_type: 'Signer') }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe 'signing features and usage' do
    it 'expands signing features while retaining workspace credentials and account overrides' do
      stub_request(:get, "#{base_url}/accounts/other")
        .with(query: { 'expand' => 'signing_features' }, headers: { 'X-Api-Key' => 'test-key' })
        .to_return(api_envelope({ 'signing_features' => { 'Embed' => true } }))

      expect(resource.get('other', expand: 'signing_features')).to eq('signing_features' => { 'Embed' => true })
      expect { resource.get(expand: 'billing') }.to raise_error(Assinafy::ValidationError)
    end

    it 'reads the workspace usage meter' do
      usage = { 'plan' => 'Pro', 'balances' => { 'documents' => { 'balance' => nil, 'limit' => nil, 'spent' => 4 } } }
      stub_request(:get, "#{base_url}/accounts/acc/usage")
        .with(headers: { 'X-Api-Key' => 'test-key' }).to_return(api_envelope(usage))

      expect(resource.usage).to eq(usage)
      expect { resource.usage('../bad') }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe 'notification policy' do
    let(:events) { { 'SignerViewed' => false, 'SignerEmailFailed' => true } }
    let(:policy) { { 'editable' => true, 'owners_receive_all' => false, 'events' => events } }

    it 'reads the workspace policy' do
      stub_request(:get, "#{base_url}/accounts/acc/notification-policy")
        .with(headers: { 'X-Api-Key' => 'test-key' }).to_return(api_envelope(policy))

      expect(resource.notification_policy).to eq(policy)
    end

    it 'sends partial flags without dropping false' do
      stub_request(:put, "#{base_url}/accounts/acc/notification-policy")
        .with(body: { 'events' => events, 'owners_receive_all' => false })
        .to_return(api_envelope(policy))

      expect(resource.update_notification_policy(events: events, owners_receive_all: false))
        .to eq(policy)
    end

    it 'can change owner delivery with an empty partial event map' do
      stub_request(:put, "#{base_url}/accounts/acc/notification-policy")
        .with(body: { 'events' => {}, 'owners_receive_all' => false }).to_return(api_envelope(policy))

      expect(resource.update_notification_policy(events: {}, owners_receive_all: false)).to eq(policy)
    end

    it 'rejects unknown, empty, and non-boolean policy values before the network' do
      invalid = [{}, { events: {} }, { unknown: true }, { owners_receive_all: nil }, { events: nil },
                 { events: { PlanLimitNear: false } }, { events: { Unknown: true } }, { events: { SignerViewed: nil } }]
      invalid.each do |payload|
        expect { resource.update_notification_policy(payload) }.to raise_error(Assinafy::ValidationError)
      end
      expect(a_request(:put, "#{base_url}/accounts/acc/notification-policy")).not_to have_been_made
    end
  end

  describe 'embedding origins' do
    let(:origin) { { 'id' => 'origin-id', 'origin' => 'https://app.example.com', 'created_at' => '2026-11-04T12:05:00Z' } }
    let(:origins_url) { "#{base_url}/accounts/acc/embed-origins" }

    it 'lists unpaginated origins with workspace credentials' do
      stub_request(:get, origins_url).with(headers: { 'X-Api-Key' => 'test-key' }).to_return(api_envelope([origin]))

      expect(resource.list_embed_origins).to eq([origin])
    end

    it 'creates and updates an exact origin and unwraps each result' do
      stub_request(:post, origins_url).with(body: { 'origin' => origin['origin'] }).to_return(api_envelope(origin))
      stub_request(:put, "#{origins_url}/origin-id").with(body: { 'origin' => origin['origin'] })
                                                    .to_return(api_envelope(origin))

      expect(resource.create_embed_origin(origin['origin'])).to eq(origin)
      expect(resource.update_embed_origin('origin-id', origin['origin'])).to eq(origin)
    end

    it 'allows loopback HTTP and HTTPS ports with trailing slash for server normalization' do
      %w[http://localhost:3000 http://127.0.0.1:8080 https://app.example.com:8443/].each do |value|
        stub_request(:post, origins_url).with(body: { 'origin' => value }).to_return(api_envelope(origin))

        expect(resource.create_embed_origin(value)).to eq(origin)
      end
    end

    it 'deletes an origin and discards the empty success payload' do
      stub_request(:delete, "#{origins_url}/origin-id").to_return(api_envelope([]))

      expect(resource.delete_embed_origin('origin-id')).to be_nil
    end

    it 'rejects non-origins and unsafe IDs before any request' do
      invalid = ['http://example.com', 'https://*.example.com', 'https://example.com/path',
                 'https://user:pass@example.com', 'https://example.com?x=1', 'https://example.com#fragment',
                 'https://example.com:65536', 'https://bad host', 'relative', nil]
      invalid.each do |value|
        expect { resource.create_embed_origin(value) }.to raise_error(Assinafy::ValidationError)
      end
      expect { resource.update_embed_origin('../id', origin['origin']) }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe 'workspace identity' do
    it 'reads a blank identity and saves a partial address' do
      url = "#{base_url}/accounts/acc/customer"
      stub_request(:get, url).to_return(api_envelope({ 'address' => { 'city' => nil } }))
      changes = { 'address' => { 'city' => 'Recife' } }
      stub_request(:put, url).with(body: changes, headers: { 'X-Api-Key' => 'test-key' })
                             .to_return(api_envelope(changes))

      expect(resource.identity['address']).to eq('city' => nil)
      expect(resource.update_identity(address: { city: 'Recife' })).to eq(changes)
    end

    it 'rejects malformed or unknown fields' do
      [{}, { email: 'invalid' }, { name: 1 }, { address: [] }, { address: { extra: 'x' } },
       { address: { line1: false } }, { extra: 'x' }, { phone_number: '1' * 33 }, { company: 'a' * 256 },
       { address: { state: 'SPO' } }].each do |body|
        expect { resource.update_identity(body) }.to raise_error(Assinafy::ValidationError)
      end
    end
  end

  describe 'credential visibility' do
    it 'preserves false flags and sends grant IDs unchanged' do
      url = "#{base_url}/accounts/acc/members/member/credentials"
      data = { 'api_key' => false, 'oauth_grants' => [] }
      stub_request(:get, url).to_return(api_envelope(data))
      flags = { api_key: false, oauth_grants: { 'grant' => false } }
      stub_request(:put, url).with(body: flags).to_return(api_envelope(data))

      expect(resource.member_credentials('member')).to eq(data)
      expect(resource.update_member_credentials('member', flags)).to eq(data)
    end

    it 'requires a user ID and boolean flags for existing credentials' do
      expect { resource.member_credentials('../') }.to raise_error(Assinafy::ValidationError)
      [{}, { api_key: 'key' }, { oauth_grants: {} }, { oauth_grants: { 'id' => 1 } },
       { oauth_grants: { '' => false } }, { other: true }].each do |body|
        expect { resource.update_member_credentials('user', body) }.to raise_error(Assinafy::ValidationError)
      end
    end
  end

  describe 'document retention' do
    let(:path) { "#{base_url}/accounts/acc/document-retention" }

    it 'reads the workspace period with owner credentials' do
      stub_request(:get, path).with(headers: { 'X-Api-Key' => 'test-key' })
                              .to_return(api_envelope({ 'period' => 'P3M' }))

      expect(resource.document_retention).to eq('period' => 'P3M')
    end

    it 'sends each permitted period and an explicit null to turn retention off' do
      ['P3M', 'P6M', 'P12M', 'P24M', 'P60M', nil].each do |period|
        body = { 'period' => period }
        stub_request(:put, "#{base_url}/accounts/other/document-retention")
          .with(body: body.to_json).to_return(api_envelope(body))

        expect(resource.update_document_retention(period, 'other')).to eq(body)
      end
    end

    it 'requires an explicit period and rejects invalid settings before a write' do
      expect { resource.update_document_retention }.to raise_error(ArgumentError)
      ['', 'P1Y', 'P4M', false, 12].each do |invalid|
        expect { resource.update_document_retention(invalid) }.to raise_error(Assinafy::ValidationError)
      end
    end

    it 'lists hidden documents with their erasure dates and pagination' do
      row = { 'id' => 'doc', 'name' => nil, 'hidden_on' => '2027-01-08', 'erases_on' => '2027-02-07' }
      stub_request(:get, "#{path}/hidden")
        .with(query: { 'page' => '2', 'per-page' => '5' })
        .to_return(json_response({ status: 200, data: [row] }, headers: { 'X-Pagination-Current-Page' => '2' }))

      expect(resource.hidden_documents(page: 2, per_page: 5)).to eq(data: [row], meta: { current_page: 2 })
    end

    it 'validates the account, document and pagination before the request' do
      expect { resource.document_retention('..') }.to raise_error(Assinafy::ValidationError)
      expect { resource.restore_hidden_document('a/b') }.to raise_error(Assinafy::ValidationError)
      [{ page: 0 }, { per_page: false }, { sort: 'name' }, []].each do |params|
        expect { resource.hidden_documents(params) }.to raise_error(Assinafy::ValidationError)
      end
    end

    it 'restores a hidden document without a body' do
      state = { 'kept' => true, 'deletes_on' => nil }
      stub_request(:put, "#{path}/hidden/doc/restore").with(body: '').to_return(api_envelope(state))

      expect(resource.restore_hidden_document('doc')).to eq(state)
    end

    it 'surfaces erasure as a 410 error' do
      stub_request(:put, "#{path}/hidden/doc/restore")
        .to_return(json_response({ status: 410, message: 'Erased' }, status: 410))

      expect { resource.restore_hidden_document('doc') }
        .to raise_error(Assinafy::ApiError) { |error| expect(error.status_code).to eq(410) }
    end
  end
end
