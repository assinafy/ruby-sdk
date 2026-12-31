# frozen_string_literal: true

RSpec.describe Assinafy::Resources::DocumentResource do
  let(:base_url)   { 'https://api.assinafy.com.br/v1' }
  let(:connection) { build_test_connection(base_url) }
  let(:resource)   { described_class.new(connection, 'acc') }

  describe '#search' do
    it 'encodes multiple statuses and tag IDs as comma-separated filters' do
      filters = { status: %w[uploaded metadata_ready], tags: %w[a b], method: 'collect' }.freeze
      stub_request(:get, "#{base_url}/accounts/acc/documents/search")
        .with(query: { status: 'uploaded,metadata_ready', tags: 'a,b', method: 'collect' }).to_return(api_envelope([]))
      expect(resource.search(nil, filters)).to eq(data: [])
      expect { resource.list(method: 'invalid') }.to raise_error(Assinafy::ValidationError)
    end

    it 'GETs the account documents/search endpoint with the documented search param' do
      stub_request(:get, "#{base_url}/accounts/acc/documents/search")
        .with(query: hash_including('search' => 'contract'))
        .to_return(api_envelope([{ 'id' => 'doc-1', 'name' => 'contract.pdf' }]))

      result = resource.search('contract')
      expect(result[:data].first['id']).to eq('doc-1')
    end

    it 'expands certification status only on document search and preserves false' do
      row = { 'id' => 'doc', 'awaiting_certification' => false }
      stub_request(:get, "#{base_url}/accounts/acc/documents/search")
        .with(query: { 'expand' => 'awaiting_certification' }).to_return(api_envelope([row]))

      expect(resource.search(nil, expand: ['awaiting_certification'])).to eq(data: [row])
      expect { resource.search(nil, expand: 'unrelated') }.to raise_error(Assinafy::ValidationError)
    end

    it 'keeps a caller-supplied search filter when no query is given' do
      stub_request(:get, "#{base_url}/accounts/acc/documents/search")
        .with(query: { 'search' => 'from-params' }).to_return(api_envelope([]))

      expect(resource.search(nil, search: 'from-params')).to eq(data: [])
    end

    it 'rejects non-Hash query parameters before making a request' do
      expect { resource.search('contract', []) }
        .to raise_error(Assinafy::ValidationError, /search parameters/)
      expect(a_request(:get, "#{base_url}/accounts/acc/documents/search")).not_to have_been_made
    end
  end

  describe '#search without a term' do
    it 'omits the optional search parameter' do
      stub_request(:get, "#{base_url}/accounts/acc/documents/search").with(query: {}).to_return(api_envelope([]))

      expect(resource.search).to eq(data: [])
    end
  end

  describe '#rename' do
    it 'rejects names longer than 255 characters without a request' do
      expect { resource.rename('doc-1', 'a' * 256) }.to raise_error(Assinafy::ValidationError, /255/)
      expect(a_request(:patch, "#{base_url}/documents/doc-1")).not_to have_been_made
    end

    it 'PATCHes /documents/{id} with the new name' do
      stub_request(:patch, "#{base_url}/documents/doc-1")
        .with(body: hash_including('name' => 'renamed.pdf'))
        .to_return(api_envelope({ 'id' => 'doc-1', 'name' => 'renamed.pdf' }))

      expect(resource.rename('doc-1', 'renamed.pdf')['name']).to eq('renamed.pdf')
    end

    it 'raises when the name is blank' do
      expect { resource.rename('doc-1', '') }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe '#details' do
    it 'raises when document ID is empty' do
      expect { resource.details('') }.to raise_error(Assinafy::ValidationError)
    end

    it 'rejects IDs that can alter the request path' do
      expect { resource.details('../users') }.to raise_error(Assinafy::ValidationError)
      expect { resource.details('doc?admin=true') }.to raise_error(Assinafy::ValidationError)
    end

    it 'fetches document details by ID' do
      stub_request(:get, "#{base_url}/documents/doc-1")
        .to_return(api_envelope({ 'id' => 'doc-1', 'status' => 'metadata_ready' }))

      result = resource.details('doc-1')
      expect(result['id']).to eq('doc-1')
    end
  end

  describe '#get' do
    it 'is an alias for details' do
      stub_request(:get, "#{base_url}/documents/doc-1")
        .to_return(api_envelope({ 'id' => 'doc-1' }))

      expect(resource.get('doc-1')['id']).to eq('doc-1')
    end
  end

  describe '#list' do
    it 'calls the list endpoint for the account' do
      stub_request(:get, "#{base_url}/accounts/acc/documents").to_return(api_envelope([]))

      result = resource.list
      expect(result[:data]).to eq([])
    end
  end

  describe '#statuses' do
    it 'calls the documented statuses endpoint' do
      stub_request(:get, "#{base_url}/documents/statuses")
        .to_return(api_envelope([{ 'code' => 'uploaded' }]))

      expect(resource.statuses.first['code']).to eq('uploaded')
    end

    it 'rejects a malformed non-Array response' do
      stub_request(:get, "#{base_url}/documents/statuses")
        .to_return(api_envelope({ 'code' => 'uploaded' }))

      expect { resource.statuses }.to raise_error(Assinafy::Error, /Array data payload/)
    end
  end

  describe '#fully_signed?' do
    it 'counts completed signers before certification and excludes an empty assignment' do
      [[2, 2, true], [2, 1, false], [0, 0, false]].each do |total, completed, expected|
        summary = { signer_count: total, completed_count: completed }
        stub_request(:get, "#{base_url}/documents/doc-1").to_return(api_envelope({ assignment: { summary: summary } }))
        expect(resource.fully_signed?('doc-1')).to be(expected)
      end
    end

    it 'returns true when document status is certificated' do
      stub_request(:get, "#{base_url}/documents/doc-1")
        .to_return(api_envelope({ 'id' => 'doc-1', 'status' => 'certificated' }))

      expect(resource.fully_signed?('doc-1')).to be true
    end

    it 'returns false when status is not certificated and summary is absent' do
      stub_request(:get, "#{base_url}/documents/doc-1")
        .to_return(api_envelope({ 'id' => 'doc-1', 'status' => 'pending_signature' }))

      expect(resource.fully_signed?('doc-1')).to be false
    end
  end

  describe '#signing_progress' do
    it 'calculates progress from assignment summary' do
      stub_request(:get, "#{base_url}/documents/doc-1")
        .to_return(api_envelope({
          'id'         => 'doc-1',
          'status'     => 'pending_signature',
          'assignment' => {
            'summary' => { 'signer_count' => 4, 'completed_count' => 2 }
          }
        }))

      result = resource.signing_progress('doc-1')
      expect(result[:total]).to      eq(4)
      expect(result[:signed]).to     eq(2)
      expect(result[:pending]).to    eq(2)
      expect(result[:percentage]).to eq(50.0)
    end
  end

  describe '#verify' do
    it 'raises when hash is empty' do
      expect { resource.verify('') }.to raise_error(Assinafy::ValidationError)
    end

    it 'calls the verify endpoint' do
      stub_request(:get, "#{base_url}/documents/abc123/verify")
        .with { |request| without_workspace_auth?(request) }
        .to_return(api_envelope({ 'is_valid' => true, 'agreement_code' => '550E8400-E29B-41D4-A716-446655440000' }))

      result = resource.verify('abc123')
      expect(result).to include('is_valid' => true, 'agreement_code' => '550E8400-E29B-41D4-A716-446655440000')
    end
  end

  describe '#delete' do
    it 'uses workspace credentials and returns nil for a successful guarded deletion' do
      stub_request(:delete, "#{base_url}/documents/doc")
        .with(query: { 'unassigned_only' => 'true' }, headers: { 'X-Api-Key' => 'test-key' }, body: nil)
        .to_return(api_envelope([]))
      expect(resource.delete('doc', unassigned_only: true)).to be_nil
    end

    it 'protects assigned documents without retrying an unconditional deletion' do
      url = "#{base_url}/documents/doc"
      stub_request(:delete, url).with(query: { unassigned_only: 'true' })
                                .to_return(json_response({ code: 'DocumentAssigned' }, status: 409))
      expect { resource.delete('doc', unassigned_only: true) }.to raise_error(Assinafy::ApiError) do |error|
        expect(error.error_code).to eq('DocumentAssigned')
      end
      expect { resource.delete('doc', unassigned_only: 'false') }.to raise_error(Assinafy::ValidationError)
      expect(a_request(:delete, url)).not_to have_been_made
    end

    it 'raises when document ID is empty' do
      expect { resource.delete('') }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe '#cancel' do
    it 'cancels with workspace credentials and returns the kept document' do
      stub = stub_request(:put, "#{base_url}/documents/doc-1/cancel")
             .with(headers: { 'X-Api-Key' => 'test-key' })
             .to_return(api_envelope({ 'id' => 'doc-1', 'status' => 'rejected_by_user' }))

      expect(resource.cancel('doc-1')).to include('status' => 'rejected_by_user')
      expect(stub).to have_been_requested
    end

    it 'exposes the refusal code of a closed document' do
      stub_request(:put, "#{base_url}/documents/doc-1/cancel")
        .to_return(json_response({ 'status' => 409, 'code' => 'DocumentClosed', 'message' => 'closed' }, status: 409))

      expect { resource.cancel('doc-1') }
        .to raise_error(Assinafy::ApiError) { |error| expect(error.error_code).to eq('DocumentClosed') }
    end

    it 'rejects path traversal before sending a request' do
      expect { resource.cancel('../doc') }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe '#download' do
    it 'supports the documented pades artifact' do
      stub_request(:get, "#{base_url}/documents/doc-1/download/pades")
        .to_return(status: 200, body: 'PDF', headers: { 'Content-Type' => 'application/pdf' })

      expect(resource.download('doc-1', 'pades')).to eq('PDF')
    end

    it 'rejects unsupported artifact names' do
      expect { resource.download('doc-1', 'unknown') }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe '#upload' do
    it 'rejects non-Hash options before making a request' do
      expect { resource.upload({ buffer: '%PDF-1.7', file_name: 'document.pdf' }, []) }
        .to raise_error(Assinafy::ValidationError, /Upload options/)
      expect(a_request(:post, "#{base_url}/accounts/acc/documents")).not_to have_been_made
    end

    it 'raises ValidationError when source is invalid' do
      expect { resource.upload(nil) }.to raise_error(Assinafy::ValidationError)
    end

    it 'raises ValidationError for an unsupported file extension' do
      expect do
        resource.upload(buffer: 'data', file_name: 'document.txt')
      end.to raise_error(Assinafy::ValidationError, /Only PDF, DOC, DOCX, ODT files/)
    end

    {
      'contract.doc'  => 'application/msword',
      'contract.DOCX' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'contract.odt'  => 'application/vnd.oasis.opendocument.text'
    }.each do |file_name, content_type|
      it "uploads #{file_name} as #{content_type} without a PDF header check" do
        stub_request(:post, "#{base_url}/accounts/acc/documents")
          .with { |request| request.body.include?("Content-Type: #{content_type}") }
          .to_return(api_envelope({ id: 'doc-1' }))

        expect(resource.upload(buffer: 'word bytes', file_name: file_name)).to eq('id' => 'doc-1')
      end
    end

    it 'raises ValidationError for empty buffer' do
      expect do
        resource.upload(buffer: '', file_name: 'document.pdf')
      end.to raise_error(Assinafy::ValidationError, /empty/)
    end

    it 'raises ValidationError when a file cannot be read' do
      expect { resource.upload('/path/that/does/not/exist.pdf') }
        .to raise_error(Assinafy::ValidationError, /Unable to read/)
    end

    it 'normalizes invalid file paths to ValidationError' do
      expect { resource.upload("bad\0path.pdf") }
        .to raise_error(Assinafy::ValidationError, /Unable to read/)
    end

    it 'bounds file reads before enforcing the maximum upload size' do
      max_bytes = described_class::MAX_UPLOAD_BYTES
      oversized = '%PDF-1.7'.dup
      allow(oversized).to receive(:bytesize).and_return(max_bytes + 1)
      allow(File).to receive(:binread).with('/tmp/oversized.pdf', max_bytes + 1).and_return(oversized)

      expect { resource.upload('/tmp/oversized.pdf') }
        .to raise_error(Assinafy::ValidationError, /25MB/)
    end

    it 'rejects a pdf extension with non-PDF content' do
      expect { resource.upload(buffer: 'plain text', file_name: 'document.pdf') }
        .to raise_error(Assinafy::ValidationError, /content is not a PDF/)
    end

    it 'reports a malformed success payload as an operational error with response context' do
      malformed_documents = [
        { 'name' => 'document.pdf' },
        { 'id' => '' },
        { 'id' => 123 },
        { 'id' => '../invalid' }
      ]

      malformed_documents.each do |document|
        stub_request(:post, "#{base_url}/accounts/acc/documents").to_return(api_envelope(document))

        expect { resource.upload(buffer: '%PDF-1.7', file_name: 'document.pdf') }
          .to raise_error do |error|
            expect(error.class).to eq(Assinafy::Error)
            expect(error.context[:document]).to eq(document)
          end
      end
    end
  end

  describe '#create_from_template' do
    %w[Email Whatsapp].each do |channel|
      it "passes biometric verification and #{channel} through template creation and estimates" do
        signer = { 'role_id' => 'role', 'id' => 'signer', 'verification_method' => 'IdDocumentFaceMatchBasic',
                   'notification_methods' => [channel], 'sign_as' => 'Party' }
        template_url = "#{base_url}/accounts/acc/templates/tmpl/documents"
        stub_request(:post, template_url).with(body: { 'signers' => [signer] })
                                         .to_return(api_envelope({ 'id' => 'doc' }))
        stub_request(:post, "#{template_url}/estimate-cost")
          .with(body: { 'signers' => [signer.except('id')] })
          .to_return(api_envelope({ 'total_credits' => 1.5 }))

        expect(resource.create_from_template('tmpl', [signer])['id']).to eq('doc')
        expect(resource.estimate_cost_from_template('tmpl', [signer])['total_credits']).to eq(1.5)
      end
    end

    it 'accepts a Unix expiration for template generation' do
      payload = { signers: [{ role_id: 'role', id: 'signer' }], expires_at: 4_000_000_000 }
      stub_request(:post, "#{base_url}/accounts/acc/templates/tmpl/documents")
        .with(body: payload.to_json).to_return(api_envelope({ id: 'doc' }))

      expect(resource.create_from_template('tmpl', payload)).to eq('id' => 'doc')
    end

    it 'posts template document payload' do
      stub_request(:post, "#{base_url}/accounts/acc/templates/tmpl/documents")
        .to_return(api_envelope({ 'id' => 'doc-1' }))

      result = resource.create_from_template(
        'tmpl',
        [{ role_id: 'role', id: 'signer' }],
        { name: 'Contract' }
      )

      expect(result['id']).to eq('doc-1')
      expect(
        a_request(:post, "#{base_url}/accounts/acc/templates/tmpl/documents")
          .with(body: hash_including('name' => 'Contract'))
      ).to have_been_made
    end

    it 'rejects non-Hash signer entries before making a request' do
      expect { resource.create_from_template('tmpl', [{ role_id: 'role', id: 'signer' }, 'bad']) }
        .to raise_error(Assinafy::ValidationError, /Signer/)
      expect(a_request(:post, "#{base_url}/accounts/acc/templates/tmpl/documents")).not_to have_been_made
    end
  end

  describe '#public_info' do
    it 'calls the public document endpoint' do
      stub_request(:get, "#{base_url}/public/documents/doc-1")
        .with { |request| without_workspace_auth?(request) }
        .to_return(api_envelope({ 'id' => 'doc-1' }))

      expect(resource.public_info('doc-1')['id']).to eq('doc-1')
    end
  end

  describe '#list_tags' do
    it 'calls the document tags endpoint' do
      stub_request(:get, "#{base_url}/accounts/acc/documents/doc-1/tags")
        .to_return(api_envelope([{ 'id' => 'tag-1', 'name' => 'Contracts' }]))

      expect(resource.list_tags('doc-1').first['id']).to eq('tag-1')
    end

    it 'requests usage counts and rejects unknown expansions' do
      stub_request(:get, "#{base_url}/accounts/acc/documents/doc-1/tags")
        .with(query: { expand: 'in_use,documents_count' }).to_return(api_envelope([{ 'documents_count' => 3 }]))

      expect(resource.list_tags('doc-1', expand: %w[in_use documents_count])).to eq([{ 'documents_count' => 3 }])
      expect { resource.list_tags('doc-1', expand: 'owner') }.to raise_error(Assinafy::ValidationError, /expand/)
    end
  end

  describe '#replace_tags' do
    it 'allows an empty array to detach every tag' do
      stub_request(:put, "#{base_url}/accounts/acc/documents/doc-1/tags")
        .to_return(api_envelope([]))

      expect(resource.replace_tags('doc-1', [])).to eq([])
      expect(
        a_request(:put, "#{base_url}/accounts/acc/documents/doc-1/tags")
          .with(body: { 'tags' => [] })
      ).to have_been_made
    end
  end

  describe '#append_tags' do
    it 'requires a nonempty array when appending tags' do
      expect { resource.append_tags('doc', []) }.to raise_error(Assinafy::ValidationError)
      expect { resource.append_tags('doc', 'tag') }.to raise_error(Assinafy::ValidationError)
    end

    it 'posts tag IDs to the append endpoint' do
      stub_request(:post, "#{base_url}/accounts/acc/documents/doc-1/tags")
        .to_return(api_envelope([{ 'id' => 'tag-1', 'name' => 'Urgent' }]))

      result = resource.append_tags('doc-1', ['tag-1'])

      expect(result.first['name']).to eq('Urgent')
      expect(
        a_request(:post, "#{base_url}/accounts/acc/documents/doc-1/tags")
          .with(body: { 'tags' => ['tag-1'] })
      ).to have_been_made
    end

    it 'sends tag names verbatim and rejects overlong names before document creation' do
      path = "#{base_url}/accounts/acc/documents/doc-1/tags"
      stub_request(:post, path).with(body: { tags: ['Signed contracts'] })
                               .to_return(api_envelope([{ id: 'tag-1', name: 'Signed contracts' }]))
      expect(resource.append_tags('doc-1', ['Signed contracts']).first['id']).to eq('tag-1')
      expect { resource.create_from_template('tmpl', [{ role_id: 'role', id: 'signer' }], tags: ['a' * 65]) }
        .to raise_error(Assinafy::ValidationError)
    end

    it 'rejects more names than one request takes' do
      tags = Array.new(1001) { |index| "tag-#{index}" }

      expect { resource.replace_tags('doc-1', tags) }.to raise_error(Assinafy::ValidationError, /1000/)
      expect { resource.append_tags('doc-1', tags) }.to raise_error(Assinafy::ValidationError, /1000/)
      expect { resource.create_from_template('tmpl', [{ role_id: 'role', id: 'signer' }], tags: tags) }
        .to raise_error(Assinafy::ValidationError, /1000/)
    end

    it 'rejects empty tag names' do
      expect { resource.append_tags('doc-1', ['']) }.to raise_error(Assinafy::ValidationError)
    end

    it 'rejects non-String tags before making a request' do
      expect { resource.append_tags('doc-1', ['tag-1', 2]) }
        .to raise_error(Assinafy::ValidationError, /must be a String/)
      expect(a_request(:post, "#{base_url}/accounts/acc/documents/doc-1/tags")).not_to have_been_made
    end
  end

  describe '#detach_tag' do
    it 'calls the detach endpoint' do
      stub_request(:delete, "#{base_url}/accounts/acc/documents/doc-1/tags/tag-1")
        .to_return(api_envelope({ 'detached' => true }))

      expect(resource.detach_tag('doc-1', 'tag-1')['detached']).to be true
    end
  end

  describe '#activities' do
    it 'fetches the document activity log' do
      stub_request(:get, "#{base_url}/documents/doc-1/activities")
        .to_return(api_envelope([{ 'id' => 8304, 'event' => 'document_uploaded' }]))

      result = resource.activities('doc-1')

      expect(result.first['event']).to eq('document_uploaded')
      expect(a_request(:get, "#{base_url}/documents/doc-1/activities")).to have_been_made
    end

    it 'rejects null instead of silently treating it as an empty list' do
      stub_request(:get, "#{base_url}/documents/doc-1/activities").to_return(api_envelope(nil))

      expect { resource.activities('doc-1') }.to raise_error(Assinafy::Error, /Array list payload/)
    end
  end

  describe '#thumbnail' do
    it 'downloads the thumbnail as raw bytes' do
      stub_request(:get, "#{base_url}/documents/doc-1/thumbnail")
        .to_return(status: 200, body: 'PNG', headers: { 'Content-Type' => 'image/png' })

      expect(resource.thumbnail('doc-1')).to eq('PNG')
      expect(a_request(:get, "#{base_url}/documents/doc-1/thumbnail")).to have_been_made
    end

    it 'raises ApiError for a successful HTTP response containing an error envelope' do
      stub_request(:get, "#{base_url}/documents/doc-1/thumbnail")
        .to_return(json_response({ 'status' => 404, 'message' => 'Not found' }))

      expect { resource.thumbnail('doc-1') }.to raise_error(Assinafy::ApiError)
    end
  end

  describe '#download_page' do
    it 'downloads a single page as raw bytes' do
      stub_request(:get, "#{base_url}/documents/doc-1/pages/page-1/download")
        .to_return(status: 200, body: 'PNG', headers: { 'Content-Type' => 'image/png' })

      expect(resource.download_page('doc-1', 'page-1')).to eq('PNG')
      expect(a_request(:get, "#{base_url}/documents/doc-1/pages/page-1/download")).to have_been_made
    end
  end

  describe 'signer access code authentication' do
    it 'reads details and original artifacts without workspace credentials' do
      details_path = "#{base_url}/documents/doc-1"
      download_path = "#{details_path}/download/original"
      stub_request(:get, details_path).with(query: { 'signer-access-code' => 'code' }) do |request|
        without_workspace_auth?(request)
      end.to_return(api_envelope({ 'id' => 'doc-1' }))
      stub_request(:get, download_path).with(query: { 'signer-access-code' => 'code' }) do |request|
        without_workspace_auth?(request)
      end.to_return(status: 200, body: 'PDF', headers: { 'Content-Type' => 'application/pdf' })

      expect(resource.details('doc-1', signer_access_code: 'code')).to include('id' => 'doc-1')
      expect(resource.download('doc-1', signer_access_code: 'code')).to eq('PDF')
    end

    it 'reads original thumbnails and pages without workspace credentials' do
      thumbnail_path = "#{base_url}/documents/doc-1/thumbnail"
      page_path = "#{base_url}/documents/doc-1/pages/page-1/download"
      [thumbnail_path, page_path].each do |path|
        stub_request(:get, path).with(query: { 'signer-access-code' => 'code' }) do |request|
          without_workspace_auth?(request)
        end.to_return(status: 200, body: 'PNG', headers: { 'Content-Type' => 'image/png' })
      end

      expect(resource.thumbnail('doc-1', signer_access_code: 'code')).to eq('PNG')
      expect(resource.download_page('doc-1', 'page-1', signer_access_code: 'code')).to eq('PNG')
    end

    it 'rejects invalid codes and workspace-only options before the network' do
      expect { resource.details('doc-1', signer_access_code: nil) }
        .to raise_error(Assinafy::ValidationError, /Signer access code/)
      expect { resource.details('doc-1', expand: 'envelope', signer_access_code: 'code') }
        .to raise_error(Assinafy::ValidationError, /workspace/)
      expect { resource.download('doc-1', 'certificated', signer_access_code: 'code') }
        .to raise_error(Assinafy::ValidationError, /original/)
      expect { resource.thumbnail('doc-1', artifact: 'certificated', signer_access_code: 'code') }
        .to raise_error(Assinafy::ValidationError, /workspace/)
      expect { resource.download_page('doc-1', 'page-1', artifact: 'certificated', signer_access_code: 'code') }
        .to raise_error(Assinafy::ValidationError, /workspace/)
    end
  end

  describe '#estimate_cost_from_template' do
    it 'posts the signers payload to the estimate-cost endpoint' do
      path = "#{base_url}/accounts/acc/templates/tmpl/documents/estimate-cost"
      stub_request(:post, path).to_return(api_envelope({ 'total_credits' => 0 }))

      result = resource.estimate_cost_from_template('tmpl', [{ role_id: 'role' }])

      expect(result['total_credits']).to eq(0)
      expect(
        a_request(:post, path).with(body: hash_including('signers' => [{ 'role_id' => 'role' }]))
      ).to have_been_made
    end
  end

  describe '#send_token' do
    let(:path) { "#{base_url}/public/documents/doc-1/send-token" }
    let(:body) { { 'channel' => 'email', 'recipient' => 'signer@example.com' } }

    it 'puts the email channel and recipient without workspace credentials' do
      stub_request(:put, path)
        .with(body: body) { |request| without_workspace_auth?(request) }
        .to_return(api_envelope({ 'document' => { 'id' => 'doc-1' } }.merge(body)))

      result = resource.send_token('doc-1', recipient: 'signer@example.com')

      expect(result).to include('channel' => 'email', 'recipient' => 'signer@example.com')
    end

    it 'sends the earlier email: keyword as the recipient' do
      stub_request(:put, path).with(body: body).to_return(api_envelope(body))

      expect(resource.send_token('doc-1', email: 'signer@example.com')).to eq(body)
    end

    [
      [{}, 'a missing recipient'],
      [{ recipient: '' }, 'a blank recipient'],
      [{ recipient: '+5511999999999' }, 'a phone number'],
      [{ recipient: 'signer@example.com', channel: 'whatsapp' }, 'the whatsapp channel'],
      [{ recipient: 'signer@example.com', channel: nil }, 'a nil channel'],
      [{ recipient: 'signer@example.com', email: 'signer@example.com' }, 'both recipient and email']
    ].each do |options, label|
      it "rejects #{label} without a request" do
        expect { resource.send_token('doc-1', **options) }.to raise_error(Assinafy::ValidationError)
        expect(a_request(:put, path)).not_to have_been_made
      end
    end
  end

  describe '#wait_until_ready' do
    it 'resumes polling after a transient timeout' do
      stub_request(:get, "#{base_url}/documents/doc-1").to_timeout.then
                                                       .to_return(api_envelope({ 'status' => 'metadata_ready' }))

      expect(resource.wait_until_ready('doc-1', poll_interval_seconds: 0.01)['status']).to eq('metadata_ready')
    end

    it 'returns the document once details reports a ready status' do
      stub_request(:get, "#{base_url}/documents/doc-1")
        .to_return(api_envelope({ 'id' => 'doc-1', 'status' => 'metadata_ready' }))

      result = resource.wait_until_ready('doc-1', max_wait_seconds: 5, poll_interval_seconds: 1)

      expect(result['status']).to eq('metadata_ready')
      expect(a_request(:get, "#{base_url}/documents/doc-1")).to have_been_made
    end

    it 'treats every post-processing status as ready' do
      %w[pending_signature pending_identity_review certificating certificated].each do |status|
        stub_request(:get, "#{base_url}/documents/doc-1")
          .to_return(api_envelope({ 'id' => 'doc-1', 'status' => status }))

        expect(resource.wait_until_ready('doc-1', max_wait_seconds: 1)['status']).to eq(status)
      end
    end

    it 'propagates API errors instead of masking them as timeouts' do
      stub_request(:get, "#{base_url}/documents/doc-1")
        .to_return(json_response({ 'status' => 401, 'message' => 'Unauthorized' }, status: 401))

      expect do
        resource.wait_until_ready('doc-1', max_wait_seconds: 5, poll_interval_seconds: 1)
      end.to raise_error(Assinafy::ApiError) { |error| expect(error.status_code).to eq(401) }
    end

    it 'stops immediately when document processing reaches a failed state' do
      stub_request(:get, "#{base_url}/documents/doc-1")
        .to_return(api_envelope({ 'id' => 'doc-1', 'status' => 'failed' }))

      error = begin
        resource.wait_until_ready('doc-1', max_wait_seconds: 5, poll_interval_seconds: 1)
      rescue Assinafy::Error => e
        e
      end

      expect(error.class).to eq(Assinafy::Error)
      expect(error.message).to include('processing failed')
      expect(error.context[:document]).to include('id' => 'doc-1', 'status' => 'failed')
    end

    it 'rejects non-positive polling intervals' do
      expect do
        resource.wait_until_ready('doc-1', max_wait_seconds: 5, poll_interval_seconds: 0)
      end.to raise_error(Assinafy::ValidationError)
    end

    it 'does not issue another request after the polling deadline' do
      stub_request(:get, "#{base_url}/documents/doc-1")
        .to_return(api_envelope({ 'id' => 'doc-1', 'status' => 'metadata_processing' }))
      allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(0, 0, 0, 1)
      allow(resource).to receive(:sleep)

      error = begin
        resource.wait_until_ready('doc-1', max_wait_seconds: 1, poll_interval_seconds: 1)
      rescue Assinafy::Error => e
        e
      end

      expect(error.class).to eq(Assinafy::Error)
      expect(error.message).to include('Timeout')
      expect(error.context).to include(document_id: 'doc-1', attempts: 1)
      expect(error.context[:document]).to include('status' => 'metadata_processing')
      expect(a_request(:get, "#{base_url}/documents/doc-1")).to have_been_made.once
    end
  end

  describe 'workflow input validation' do
    it 'lets a signer also be the copy receiver but not fill one role twice' do
      signers = [{ role_id: 'a', id: 'signer' }, { role_id: 'b', id: 'signer' }]
      stub_request(:post, "#{base_url}/accounts/acc/templates/template/documents")
        .with(body: { signers: signers }).to_return(api_envelope({ id: 'doc' }))
      expect(resource.create_from_template('template', signers)).to eq('id' => 'doc')
      expect { resource.create_from_template('template', [signers.first] * 2) }
        .to raise_error(Assinafy::ValidationError, /distinct signer IDs/)
    end

    it 'requires a name to bind a template role by email' do
      expect { resource.create_from_template('template', [{ role_id: 'a', email: 'a@example.com' }]) }
        .to raise_error(Assinafy::ValidationError, /name/)
    end

    it 'prices several contacts in one role with their steps, embedding and hidden signers' do
      body = { signers: [{ role_id: 'a', verification_method: 'Email', step: 1 },
                         { role_id: 'a', step: 2, embedded: true }], hide_signers: true, hide_signer_count: false }
      stub_request(:post, "#{base_url}/accounts/acc/templates/template/documents/estimate-cost")
        .with(body: body).to_return(api_envelope({ total_credits: 0 }))
      expect(resource.estimate_cost_from_template('template', body)).to eq('total_credits' => 0)
    end

    it 'leaves a copy receiver certificate method to the server when signers are hidden' do
      body = { signers: [{ role_id: 'copy', verification_method: 'DigitalCertificate' }], hide_signers: true }
      stub_request(:post, "#{base_url}/accounts/acc/templates/template/documents/estimate-cost")
        .with(body: body).to_return(api_envelope({ total_credits: 0 }))
      expect(resource.estimate_cost_from_template('template', body)).to eq('total_credits' => 0)
      count_only = { signers: body[:signers], hide_signer_count: true }
      expect { resource.estimate_cost_from_template('template', count_only) }
        .to raise_error(Assinafy::ValidationError, /hide_signer_count/)
    end

    it 'sends text, numeric and checked editor values and rejects anything else' do
      signers = [{ role_id: 'role', id: 'signer' }]
      fields = ['text', 0, 1.5, true].map { |value| { field_id: 'field', value: value } }
      stub_request(:post, "#{base_url}/accounts/acc/templates/template/documents")
        .with(body: { signers: signers, editor_fields: fields }).to_return(api_envelope({ id: 'doc' }))
      expect(resource.create_from_template('template', signers, editor_fields: fields)).to eq('id' => 'doc')

      [false, '', [], Float::NAN].each do |value|
        expect do
          resource.create_from_template('template', signers, editor_fields: [{ field_id: 'field', value: value }])
        end.to raise_error(Assinafy::ValidationError)
      end
    end

    it 'rejects template signers without required role or signer IDs' do
      expect { resource.create_from_template('template', [{ full_name: 'Example' }]) }
        .to raise_error(Assinafy::ValidationError, /role ID/)
      expect { resource.create_from_template('template', [{ role_id: 'role' }]) }
        .to raise_error(Assinafy::ValidationError, /email/)
      expect { resource.estimate_cost_from_template('template', [{ role_id: 'role', verification_method: 'SMS' }]) }
        .to raise_error(Assinafy::ValidationError, /verification_method/)
    end

    it 'rejects invalid editor fields and template options before creating a document' do
      expect do
        resource.create_from_template('template', [{ role_id: 'role', id: 'signer' }],
                                      editor_fields: [{ field_id: 'field', value: nil }])
      end.to raise_error(Assinafy::ValidationError, /Editor field value/)
      expect { resource.create_from_template('template', [{ role_id: 'role', id: 'signer' }], []) }
        .to raise_error(Assinafy::ValidationError, /options/)
    end

    it 'rejects non-finite polling intervals and non-string document names' do
      [Float::INFINITY, Float::NAN, Complex(1, 1)].each do |interval|
        expect { resource.wait_until_ready('doc', max_wait_seconds: interval) }
          .to raise_error(Assinafy::ValidationError, /positive numbers/)
      end
      expect { resource.rename('doc', 123) }.to raise_error(Assinafy::ValidationError, /String/)
    end
  end

  describe '#list tags filter' do
    it 'sends an Array of tag IDs comma-separated' do
      stub_request(:get, "#{base_url}/accounts/acc/documents").with(query: { 'tags' => 't1,t2' })
                                                              .to_return(api_envelope([]))

      expect(described_class.new(connection, 'acc').list(tags: %w[t1 t2])).to eq(data: [])
    end
  end

  describe 'template generation controls' do
    it 'sends the signature image flag for creation and estimation without pricing contact data' do
      path = "#{base_url}/accounts/acc/templates/template/documents"
      body = { signers: [{ id: 's', role_id: 'r' }], require_signature_image: false }
      stub_request(:post, path).with(body: body).to_return(api_envelope({ 'id' => 'doc' }))
      stub_request(:post, "#{path}/estimate-cost").with(body: body.merge(signers: [{ role_id: 'r' }]))
                                                  .to_return(api_envelope({ total_credits: 0 }))
      expect(resource.create_from_template('template', body)).to eq('id' => 'doc')
      expect(resource.estimate_cost_from_template('template', body)).to eq('total_credits' => 0)
      expect { resource.create_from_template('template', body, require_signature_image: 'true') }
        .to raise_error(Assinafy::ValidationError, /require_signature_image/)
    end

    [
      { 'verification_method' => 'DigitalCertificate' },
      { 'verification_method' => 'Email', 'step' => 1 }
    ].each do |signing_options|
      it "leaves copy receivers out of role-dependent step validation for #{signing_options}" do
        body = { 'signers' => [
          { 'role_id' => 'sign-role', 'id' => 'signer' }.merge(signing_options),
          { 'role_id' => 'copy-role', 'id' => 'copy' }
        ] }
        path = "#{base_url}/accounts/acc/templates/template"
        stub_request(:post, "#{path}/documents").with(body: body).to_return(api_envelope({ 'id' => 'doc' }))
        priced = body['signers'].map { |ref| ref.except('id') }
        stub_request(:post, "#{path}/documents/estimate-cost")
          .with(body: { 'signers' => priced }).to_return(api_envelope({ 'total_credits' => 1 }))

        expect(resource.create_from_template('template', body)['id']).to eq('doc')
        expect(resource.estimate_cost_from_template('template', body)['total_credits']).to eq(1)
      end
    end

    it 'extracts idempotency from a full payload without changing the caller payload' do
      payload = { signers: [{ role_id: 'role', id: 'signer' }], idempotency_key: 'request-1' }
      stub_request(:post, "#{base_url}/accounts/acc/templates/template/documents")
        .with(body: { signers: payload[:signers] }, headers: { 'Idempotency-Key' => 'request-1' })
        .to_return(api_envelope({ 'id' => 'doc' }))

      expect(resource.create_from_template('template', payload)['id']).to eq('doc')
      expect(payload[:idempotency_key]).to eq('request-1')
    end

    it 'lets options override an idempotency key in a full payload' do
      payload = { 'signers' => [{ 'role_id' => 'role', 'id' => 'signer' }], 'idempotency_key' => 'old' }
      stub_request(:post, "#{base_url}/accounts/acc/templates/template/documents")
        .with(body: { signers: payload['signers'] }, headers: { 'Idempotency-Key' => 'new' })
        .to_return(api_envelope({ 'id' => 'doc' }))

      expect(resource.create_from_template('template', payload, idempotency_key: 'new')['id']).to eq('doc')
    end

    it 'accepts an email signer and sends idempotency as a header, with the credit ceiling in JSON' do
      body = { 'signers' => [{ 'role_id' => 'role', 'email' => 'signer@example.com', 'name' => 'Example Signer',
                              'embedded' => true }], 'max_total_credits' => 0 }
      path = "#{base_url}/accounts/acc/templates/template/documents"
      stub_request(:post, path).with(body: body, headers: { 'Idempotency-Key' => 'request-1' })
                               .to_return(api_envelope({ 'id' => 'doc', 'status' => 'uploaded', 'assignment' => nil }))

      result = resource.create_from_template('template', body, { idempotency_key: 'request-1' })
      expect(result).to include('status' => 'uploaded', 'assignment' => nil)
    end

    it 'rejects malformed contact, editor value, credit ceiling and idempotency keys before sending' do
      signer = { role_id: 'role', id: 'signer' }
      expect { resource.create_from_template('template', [{ role_id: 'role', email: 'invalid' }]) }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.create_from_template('template', [signer], name: []) }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.create_from_template('template', [signer], max_total_credits: -1) }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.create_from_template('template', [signer], idempotency_key: "bad\r\nkey") }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.create_from_template('template', [signer], idempotency_key: false) }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.create_from_template('template', [signer.merge(step: 0)]) }
        .to raise_error(Assinafy::ValidationError, /positive Integer/)
      expect do
        resource.create_from_template('template', [signer], editor_fields: [{ field_id: 'field', value: '' }])
      end.to raise_error(Assinafy::ValidationError)
      expect(a_request(:post, %r{/templates/template/documents})).not_to have_been_made
    end
  end

  describe 'envelope filters and expansion' do
    it 'expands an envelope through both document readers' do
      stub_request(:get, "#{base_url}/documents/doc-1")
        .with(query: { 'expand' => 'envelope_id,envelope' })
        .to_return(api_envelope({ 'id' => 'doc-1', 'envelope_id' => 'env',
'envelope' => { 'id' => 'env', 'name' => 'Pack' } }))

      expect(resource.details('doc-1', expand: %w[envelope_id envelope])['envelope_id']).to eq('env')
      expect(resource.get('doc-1', expand: 'envelope_id,envelope')['envelope']).to eq('id' => 'env', 'name' => 'Pack')
    end

    it 'forwards the envelope filter through list and search' do
      stub_request(:get, "#{base_url}/accounts/acc/documents")
        .with(query: { 'envelope_id' => 'env' }).to_return(api_envelope([]))
      stub_request(:get, "#{base_url}/accounts/acc/documents/search")
        .with(query: { 'envelope_id' => 'env' }).to_return(api_envelope([]))

      expect(resource.list(envelope_id: 'env')).to eq(data: [])
      expect(resource.search(nil, envelope_id: 'env')).to eq(data: [])
    end

    it 'rejects invalid filters and expansion lists before a request' do
      [false, [], %w[envelope secret], 'envelope,', ''].each do |value|
        expect { resource.details('doc-1', expand: value) }.to raise_error(Assinafy::ValidationError)
      end
      expect { resource.list(envelope_id: []) }.to raise_error(Assinafy::ValidationError)
      expect { resource.search(nil, envelope_id: 123) }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe 'signed page renders' do
    it 'requests signed thumbnails and pages with workspace credentials' do
      %W[#{base_url}/documents/doc-1/thumbnail #{base_url}/documents/doc-1/pages/page-1/download].each do |url|
        stub_request(:get, url).with(query: { 'artifact' => 'certificated' }, headers: { 'X-Api-Key' => 'test-key' })
                               .to_return(status: 200, body: 'PNG', headers: { 'Content-Type' => 'image/png' })
      end

      expect(resource.thumbnail('doc-1', artifact: 'certificated')).to eq('PNG')
      expect(resource.download_page('doc-1', 'page-1', artifact: 'certificated')).to eq('PNG')
      expect { resource.thumbnail('doc-1', artifact: false) }.to raise_error(Assinafy::ValidationError)
    end

    it 'preserves a rendering Retry-After failure without retrying' do
      request = stub_request(:get, "#{base_url}/documents/doc-1/thumbnail")
                .with(query: { 'artifact' => 'certificated' })
                .to_return(json_response({ message: 'Rendering' }, status: 503, headers: { 'Retry-After' => '5' }))

      expect { resource.thumbnail('doc-1', artifact: 'certificated') }
        .to raise_error(Assinafy::ApiError) { |error| expect(error.retry_after).to eq(5) }
      expect(request).to have_been_requested.once
    end
  end

  describe '#activities_page' do
    it 'retains pagination while activities keeps its Array return' do
      response = { status: 200, data: [{ 'id' => 1, 'event' => 'document_uploaded' }] }
      headers = { 'X-Pagination-Current-Page' => '2', 'X-Pagination-Per-Page' => '20',
                  'X-Pagination-Total-Count' => '21', 'X-Pagination-Page-Count' => '2' }
      stub_request(:get, "#{base_url}/documents/doc-1/activities")
        .with(query: { 'sort' => 'id', 'page' => '2', 'per-page' => '20' })
        .to_return(json_response(response, headers: headers))

      result = resource.activities_page('doc-1', sort: 'id', page: 2, per_page: 20)
      expect(result[:meta]).to eq(current_page: 2, per_page: 20, total: 21, last_page: 2)
      expect(resource.activities('doc-1', sort: 'id', page: 2, per_page: 20)).to eq(response[:data])
    end

    it 'validates activity parameters before requesting' do
      [nil, { sort: 'name' }, { page: 0 }, { per_page: 0 }, { page: '2' }].each do |params|
        expect { resource.activities_page('doc-1', params) }.to raise_error(Assinafy::ValidationError)
      end
    end
  end

  describe 'document recipients and notifications' do
    let(:resource) { described_class.new(build_test_connection, 'acc') }

    it 'reads capacities, watchers and notification history using workspace authentication' do
      { signer_capacities: 'signer-capacities', watchers: 'watchers',
        notification_history: 'notification-history' }.each do |method, path|
        stub_request(:get, "https://api.assinafy.com.br/v1/documents/doc/#{path}")
          .with(headers: { 'X-Api-Key' => 'test-key' }).to_return(api_envelope([]))
        expect(resource.public_send(method, 'doc')).to eq([])
        expect { resource.public_send(method, '../doc') }.to raise_error(Assinafy::ValidationError)
      end
    end

    it 'replaces and clears watchers without dropping an empty list' do
      [['contact'], []].each do |ids|
        stub_request(:put, 'https://api.assinafy.com.br/v1/documents/doc/watchers')
          .with(body: { watcher_ids: ids }.to_json).to_return(api_envelope(ids.map { |id| { id: id } }))
        expect(resource.set_watchers('doc', ids)).to eq(ids.map { |id| { 'id' => id } })
      end
    end

    it 'rejects invalid watcher lists locally and malformed server list responses' do
      [nil, 'contact', [''], ['../contact'], Array.new(11, 'contact')].each do |ids|
        expect { resource.set_watchers('doc', ids) }.to raise_error(Assinafy::ValidationError)
      end
      stub_request(:get, 'https://api.assinafy.com.br/v1/documents/doc/watchers').to_return(api_envelope({}))
      expect { resource.watchers('doc') }.to raise_error(Assinafy::Error, /Array/)
    end
  end

  describe 'team visibility' do
    it 'keeps team visibility on inline uploads' do
      stub_request(:post, "#{base_url}/accounts/acc/documents")
        .with { |request| request.body.include?('name="team_id"') && request.body.include?('legal') }
        .to_return(api_envelope({ id: 'doc', team_id: 'legal' }))

      upload = resource.upload(buffer: '%PDF-1.7', file_name: 'contract.pdf', team_id: 'legal')
      expect(upload['team_id']).to eq('legal')
    end

    it 'clears a team only with explicit nil' do
      stub_request(:put, "#{base_url}/documents/doc/team").with(body: { team_id: nil })
                                                          .to_return(api_envelope({ 'team_id' => nil }))

      expect(resource.set_team('doc', nil)).to eq('team_id' => nil)
      expect { resource.set_team('doc', '') }.to raise_error(Assinafy::ValidationError)
      expect { resource.upload('contract.pdf', team_id: false) }.to raise_error(Assinafy::ValidationError)
    end

    it 'sends the team and contact only on creation, keeping the estimate limited to pricing fields' do
      path = "#{base_url}/accounts/acc/templates/template/documents"
      payload = { team_id: 'legal', signers: [{ role_id: 'role', email: 'a@example.com', name: 'Example' }] }
      stub_request(:post, path).with(body: payload).to_return(api_envelope({ 'team_id' => 'legal' }))
      stub_request(:post, "#{path}/estimate-cost").with(body: { signers: [{ role_id: 'role' }] })
                                                  .to_return(api_envelope({ 'total_credits' => 0 }))

      expect(resource.create_from_template('template', payload)['team_id']).to eq('legal')
      expect(resource.estimate_cost_from_template('template', payload)['total_credits']).to eq(0)
      expect { resource.create_from_template('template', payload, team_id: '') }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe 'retention' do
    it 'reads a hiding notice and keeps the document without a request body' do
      path = "#{base_url}/documents/doc/retention"
      notice = { 'deletes_on' => '2027-01-08', 'kept' => false }
      kept = { 'deletes_on' => nil, 'kept' => true }
      stub_request(:get, path).to_return(api_envelope(notice))
      stub_request(:put, "#{path}/keep").with(headers: { 'X-Api-Key' => 'test-key' }, body: '')
                                        .to_return(api_envelope(kept))

      expect(resource.retention('doc')).to eq(notice)
      expect(resource.keep('doc')).to eq(kept)
    end

    it 'rejects invalid IDs before reading or keeping a document' do
      expect { resource.retention('') }.to raise_error(Assinafy::ValidationError)
      expect { resource.keep('../doc') }.to raise_error(Assinafy::ValidationError)
    end
  end
end
