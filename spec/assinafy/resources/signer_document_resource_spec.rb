# frozen_string_literal: true

RSpec.describe Assinafy::Resources::SignerDocumentResource do
  let(:base_url)   { 'https://api.assinafy.com.br/v1' }
  let(:connection) { build_test_connection(base_url) }
  let(:resource)   { described_class.new(connection) }

  describe '#search' do
    it 'uses the same filters for workspace and signer reads without mixing credentials' do
      url = "#{base_url}/signers/signer/documents"
      filters = { 'method' => 'virtual', 'status' => %w[uploaded metadata_ready], 'per_page' => 5 }
      query = { 'method' => 'virtual', 'status' => 'uploaded,metadata_ready', 'per-page' => '5' }
      stub_request(:get, url).with(query: query.merge('signer-access-code' => 'code')) do |req|
        without_workspace_auth?(req)
      end.to_return(api_envelope([]))
      stub_request(:get, "#{url}/search")
        .with(query: query.merge('tags' => 'a,b'), headers: { 'X-Api-Key' => 'test-key' })
        .to_return(api_envelope([]))

      expect(resource.list('signer', filters, signer_access_code: 'code')).to eq(data: [])
      expect(resource.search_as_workspace('signer', nil, filters.merge(tags: %w[a b]))).to eq(data: [])
      expect { resource.list_as_workspace('signer', envelope_id: []) }.to raise_error(Assinafy::ValidationError)
    end

    it 'keeps a caller-supplied search filter when no query is given' do
      url = "#{base_url}/signers/signer-1/documents/search"
      stub_request(:get, url).with(query: { 'search' => 'from-params', 'signer-access-code' => 'code' })
                             .to_return(api_envelope([]))
      stub_request(:get, url).with(query: { 'search' => 'from-params' }).to_return(api_envelope([]))

      expect(resource.search('signer-1', nil, { search: 'from-params' }, signer_access_code: 'code')).to eq(data: [])
      expect(resource.search_as_workspace('signer-1', nil, { search: 'from-params' })).to eq(data: [])
    end

    it 'rejects a missing or nil access code instead of falling back to workspace credentials' do
      expect { resource.search('signer-1', 'contract') }.to raise_error(Assinafy::ValidationError, /Signer access code/)
      expect { resource.search('signer-1', 'contract', {}, signer_access_code: nil) }
        .to raise_error(Assinafy::ValidationError, /Signer access code/)
      expect(a_request(:get, %r{/signers/signer-1/documents/search})).not_to have_been_made
    end

    it 'omits the optional search term when nil' do
      stub_request(:get, "#{base_url}/signers/signer-1/documents/search")
        .with(query: { 'signer-access-code' => 'code' }).to_return(api_envelope([]))

      expect(resource.search('signer-1', nil, {}, signer_access_code: 'code')).to eq(data: [])
    end

    it 'passes the signer-access-code as a query param when given' do
      stub_request(:get, "#{base_url}/signers/signer-1/documents/search")
        .with(query: hash_including('signer-access-code' => 'code')) do |request|
          without_workspace_auth?(request)
        end
        .to_return(api_envelope([]))

      resource.search('signer-1', 'audit', {}, signer_access_code: 'code')
      expect(
        a_request(:get, "#{base_url}/signers/signer-1/documents/search")
          .with(query: hash_including('signer-access-code' => 'code'))
      ).to have_been_made
    end

    it 'rejects blank access codes and non-Hash params before making a request' do
      expect do
        resource.search('signer-1', 'audit', {}, signer_access_code: ' ')
      end.to raise_error(Assinafy::ValidationError, /Signer access code/)
      expect { resource.search('signer-1', 'audit', []) }
        .to raise_error(Assinafy::ValidationError, /query parameters/)
      expect(a_request(:get, "#{base_url}/signers/signer-1/documents/search")).not_to have_been_made
    end

    it 'isolates an access code supplied through legacy params from workspace credentials' do
      stub_request(:get, "#{base_url}/signers/signer-1/documents/search")
        .with(query: hash_including('signer-access-code' => 'legacy-code')) do |request|
          without_workspace_auth?(request)
        end
        .to_return(api_envelope([]))

      resource.search('signer-1', 'contract', { signer_access_code: 'legacy-code' })

      expect(
        a_request(:get, "#{base_url}/signers/signer-1/documents/search")
          .with(query: hash_including('signer-access-code' => 'legacy-code'))
      ).to have_been_made
    end
  end

  describe 'workspace-credential variants' do
    it 'lists with the workspace API key and no access code' do
      stub_request(:get, "#{base_url}/signers/signer-1/documents")
        .with(query: { 'page' => '1', 'per-page' => '15' }, headers: { 'X-Api-Key' => 'test-key' })
        .to_return(api_envelope([{ 'id' => 'doc-1' }]))

      expect(resource.list_as_workspace('signer-1', { page: 1, per_page: 15 })[:data].first['id']).to eq('doc-1')
    end

    it 'searches with the workspace API key and no access code' do
      stub_request(:get, "#{base_url}/signers/signer-1/documents/search")
        .with(query: { 'search' => 'contract' }, headers: { 'X-Api-Key' => 'test-key' })
        .to_return(api_envelope([]))

      expect(resource.search_as_workspace('signer-1', 'contract')).to eq(data: [])
    end

    it 'refuses an access code mixed into workspace params' do
      expect { resource.list_as_workspace('signer-1', { signer_access_code: 'code' }) }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.search_as_workspace('signer-1', nil, { 'signer-access-code' => 'code' }) }
        .to raise_error(Assinafy::ValidationError)
      expect(a_request(:get, %r{/signers/signer-1/documents})).not_to have_been_made
    end
  end

  describe '#current' do
    it 'calls the current signer document endpoint' do
      stub_request(:get, "#{base_url}/signers/signer-1/document")
        .with(query: hash_including('signer-access-code' => 'code')) do |request|
          without_workspace_auth?(request)
        end
        .to_return(api_envelope({ 'id' => 'doc-1' }))

      result = resource.current('signer-1', signer_access_code: 'code')

      expect(result['id']).to eq('doc-1')
    end

    it 'rejects nil and blank access codes before making a request' do
      [nil, '', ' '].each do |code|
        expect { resource.current('signer-1', signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end
      expect(a_request(:get, "#{base_url}/signers/signer-1/document")).not_to have_been_made
    end
  end

  describe '#list' do
    it 'calls the signer documents endpoint with filters' do
      stub_request(:get, "#{base_url}/signers/signer-1/documents")
        .with(query: hash_including('signer-access-code' => 'code', 'status' => 'pending_signature')) do |request|
          without_workspace_auth?(request)
        end
        .to_return(api_envelope([{ 'id' => 'doc', 'is_readable' => false }]))

      result = resource.list('signer-1', { status: 'pending_signature' }, signer_access_code: 'code')
      expect(result[:data].first.fetch('is_readable')).to be(false)

      expect(
        a_request(:get, "#{base_url}/signers/signer-1/documents")
          .with(query: hash_including('signer-access-code' => 'code'))
      ).to have_been_made
    end

    it 'rejects a missing or nil access code instead of falling back to workspace credentials' do
      expect { resource.list('signer-1') }.to raise_error(Assinafy::ValidationError, /Signer access code/)
      expect { resource.list('signer-1', {}, signer_access_code: nil) }
        .to raise_error(Assinafy::ValidationError, /Signer access code/)
      expect(a_request(:get, %r{/signers/signer-1/documents})).not_to have_been_made
    end

    it 'rejects blank access codes and non-Hash params before making a request' do
      expect do
        resource.list('signer-1', {}, signer_access_code: '')
      end.to raise_error(Assinafy::ValidationError, /Signer access code/)
      expect { resource.list('signer-1', []) }
        .to raise_error(Assinafy::ValidationError, /query parameters/)
      expect(a_request(:get, "#{base_url}/signers/signer-1/documents")).not_to have_been_made
    end

    it 'isolates a hyphenated access-code param from workspace credentials' do
      stub_request(:get, "#{base_url}/signers/signer-1/documents")
        .with(query: hash_including('signer-access-code' => 'legacy-code')) do |request|
          without_workspace_auth?(request)
        end
        .to_return(api_envelope([]))

      resource.list('signer-1', { 'signer-access-code' => 'legacy-code' })

      expect(
        a_request(:get, "#{base_url}/signers/signer-1/documents")
          .with(query: hash_including('signer-access-code' => 'legacy-code'))
      ).to have_been_made
    end
  end

  describe '#sign_multiple' do
    it 'sends a boolean scroll declaration for the whole batch with signer credentials only' do
      query = { 'signer-access-code' => 'code', 'scrolled_to_end' => 'true' }
      stub_request(:put, "#{base_url}/signers/documents/sign-multiple")
        .with(query: query, body: { document_ids: %w[a b] }) { |req| without_workspace_auth?(req) }
        .to_return(api_envelope([]))
      expect(resource.sign_multiple(%w[a b], signer_access_code: 'code', scrolled_to_end: true)).to eq([])
      expect { resource.sign_multiple(['a'], signer_access_code: 'code', scrolled_to_end: 1) }
        .to raise_error(Assinafy::ValidationError)
    end

    it 'requires at least one document ID' do
      expect do
        resource.sign_multiple([], signer_access_code: 'code')
      end.to raise_error(Assinafy::ValidationError)
    end

    it 'uses signer-only authentication and validates every document ID' do
      path = "#{base_url}/signers/documents/sign-multiple"
      stub_request(:put, path)
        .with(query: hash_including('signer-access-code' => 'code')) do |request|
          without_workspace_auth?(request)
        end
        .to_return(api_envelope([]))

      expect(resource.sign_multiple(%w[doc-1 doc-2], signer_access_code: 'code')).to eq([])
      expect { resource.sign_multiple(['doc-1', 2], signer_access_code: 'code') }
        .to raise_error(Assinafy::ValidationError, /Document ID/)
    end

    it 'rejects nil and blank access codes before making a request' do
      [nil, ' '].each do |code|
        expect { resource.sign_multiple(['doc-1'], signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end
      expect(a_request(:put, "#{base_url}/signers/documents/sign-multiple")).not_to have_been_made
    end
  end

  describe '#decline_multiple' do
    it 'puts the document IDs and decline reason to the decline-multiple endpoint' do
      stub_request(:put, "#{base_url}/signers/documents/decline-multiple")
        .with(
          query: hash_including('signer-access-code' => 'code'),
          body:  hash_including('document_ids' => %w[doc-1 doc-2], 'decline_reason' => 'Unfavorable terms.')
        ) { |request| without_workspace_auth?(request) }
        .to_return(api_envelope([]))

      resource.decline_multiple(%w[doc-1 doc-2], decline_reason: 'Unfavorable terms.', signer_access_code: 'code')

      expect(
        a_request(:put, "#{base_url}/signers/documents/decline-multiple")
          .with(
            query: hash_including('signer-access-code' => 'code'),
            body:  hash_including('document_ids' => %w[doc-1 doc-2], 'decline_reason' => 'Unfavorable terms.')
          )
      ).to have_been_made
    end

    it 'rejects a blank access code and mixed document-ID types without making a request' do
      expect do
        resource.decline_multiple(['doc-1'], decline_reason: 'No', signer_access_code: '')
      end.to raise_error(Assinafy::ValidationError, /Signer access code/)
      expect do
        resource.decline_multiple(['doc-1', 2], decline_reason: 'No', signer_access_code: 'code')
      end.to raise_error(Assinafy::ValidationError, /Document ID/)
      expect(a_request(:put, "#{base_url}/signers/documents/decline-multiple")).not_to have_been_made
    end

    it 'rejects a non-String or blank decline reason before making a request' do
      [nil, ' ', 123].each do |reason|
        expect do
          resource.decline_multiple(['doc-1'], decline_reason: reason, signer_access_code: 'code')
        end.to raise_error(Assinafy::ValidationError, /Decline reason/)
      end

      expect(a_request(:put, "#{base_url}/signers/documents/decline-multiple")).not_to have_been_made
    end
  end

  describe '#download' do
    it 'uses the signer access code and defaults to the original PDF' do
      path = "#{base_url}/signers/signer-1/documents/doc-1/download/original"
      stub_request(:get, path).with(query: { 'signer-access-code' => 'code' }) do |request|
        without_workspace_auth?(request)
      end.to_return(status: 200, body: 'PDF', headers: { 'Content-Type' => 'application/pdf' })

      expect(resource.download('signer-1', 'doc-1', signer_access_code: 'code')).to eq('PDF')
    end

    it 'rejects missing credentials and every artifact but the original before sending' do
      expect { resource.download('signer-1', 'doc-1') }.to raise_error(ArgumentError, /signer_access_code/)
      expect { resource.download('signer-1', 'doc-1', signer_access_code: nil) }
        .to raise_error(Assinafy::ValidationError, /Signer access code/)
      ['../users', 'certificated'].each do |artifact|
        expect { resource.download('signer-1', 'doc-1', artifact, signer_access_code: 'code') }
          .to raise_error(Assinafy::ValidationError, /artifact must be one of: original/)
      end
      expect(a_request(:get, %r{/download/})).not_to have_been_made
    end
  end

  describe 'certified copies and envelope context' do
    it 'expands envelope metadata on the current signer document' do
      stub_request(:get, "#{base_url}/signers/signer/document")
        .with(query: { 'signer-access-code' => 'code',
                       'expand'             => 'envelope' }).to_return(api_envelope({ 'id' => 'doc' }))

      expect(resource.current('signer', signer_access_code: 'code', expand: 'envelope')).to eq('id' => 'doc')
      expect { resource.current('signer', signer_access_code: 'code', expand: 'secrets') }
        .to raise_error(Assinafy::ValidationError)
    end

    it 'sends a certified copy using only the signer access code' do
      result = { 'available' => true, 'notification_method' => 'Email', 'resends_left' => nil,
                 'sent_to' => 's***@example.com' }
      stub_request(:post, "#{base_url}/sign/certified-copy")
        .with(query: { 'signer-access-code' => 'code' }, body: { 'document_id' => 'doc' }) do |request|
          without_workspace_auth?(request)
        end.to_return(api_envelope(result))

      expect(resource.send_certified_copy(signer_access_code: 'code', document_id: 'doc')).to eq(result)
      expect { resource.send_certified_copy(signer_access_code: '') }.to raise_error(Assinafy::ValidationError)
      expect { resource.send_certified_copy(signer_access_code: 'code', document_id: []) }
        .to raise_error(Assinafy::ValidationError)
    end

    it 'downloads both certified variants with only a link token' do
      token = 'ab' * 32
      ['', '/pades'].each do |suffix|
        stub_request(:get, "#{base_url}/signers/downloads/#{token}#{suffix}") do |request|
          without_workspace_auth?(request) && request.uri.query.nil?
        end.to_return(status: 200, body: 'PDF', headers: { 'Content-Type' => 'application/pdf' })
      end

      expect(resource.download_certified_copy(token)).to eq('PDF')
      expect(resource.download_certified_copy(token, pades: true)).to eq('PDF')
      expect { resource.download_certified_copy('../token') }.to raise_error(Assinafy::ValidationError)
      expect { resource.download_certified_copy(token, pades: 'true') }.to raise_error(Assinafy::ValidationError)
    end

    it 'validates the download token and reports a missing PAdES version' do
      ['a' * 63, 'F' * 64, 'z' * 64].each do |token|
        expect { resource.download_certified_copy(token) }.to raise_error(Assinafy::ValidationError)
      end

      token = 'd' * 64
      stub_request(:get, "#{base_url}/signers/downloads/#{token}/pades")
        .to_return(json_response({ message: 'No PAdES version' }, status: 404))
      expect { resource.download_certified_copy(token, pades: true) }
        .to raise_error(Assinafy::ApiError) { |error| expect(error.status_code).to eq(404) }
    end

    it 'surfaces an expired-link redirect without following it' do
      token = 'c' * 64
      path = "#{base_url}/signers/downloads/#{token}"
      stub_request(:get, path).to_return(status: 302, headers: { 'Location' => 'https://example.com/expired' })

      expect { resource.download_certified_copy(token) }.to raise_error(Assinafy::ApiError) do |error|
        expect(error.status_code).to eq(302)
      end
      expect(a_request(:get, 'https://example.com/expired')).not_to have_been_made
    end

    it 'resends from an expired link without workspace credentials' do
      path = "#{base_url}/signers/downloads/#{'a' * 64}/resend"
      stub_request(:post, path).with { |request| without_workspace_auth?(request) }
                               .to_return(api_envelope({ 'available' => false, 'resends_left' => 0 }))

      expect(resource.resend_certified_copy('a' * 64)).to include('resends_left' => 0)
      ['', 'link-token', 'A' * 64].each do |token|
        expect { resource.resend_certified_copy(token) }.to raise_error(Assinafy::ValidationError)
      end
    end
  end
end
