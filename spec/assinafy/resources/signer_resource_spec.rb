# frozen_string_literal: true

RSpec.describe Assinafy::Resources::SignerResource do
  let(:base_url)   { 'https://api.assinafy.com.br/v1' }
  let(:connection) do
    build_test_connection(base_url).tap do |configured_connection|
      configured_connection.headers['Authorization'] = 'Bearer workspace-token'
    end
  end
  let(:resource) { described_class.new(connection, 'test-account') }

  describe 'replacing a contact' do
    let(:url) { "#{base_url}/accounts/test-account/signers/s" }

    it 'cancels links already sent only when a new contact replaces the old one' do
      body = { email: 'new@example.com', cancel_previous_links: true }
      stub_request(:put, url).with(body: body).to_return(api_envelope({ id: 's' }))
      expect(resource.update('s', body)).to eq('id' => 's')

      [{ email: nil }, { phone: '' }].each do |cleared|
        expect { resource.update('s', { cancel_previous_links: true, **cleared }) }
          .to raise_error(Assinafy::ValidationError, /cleared/)
      end
      expect { resource.update('s', cancel_previous_links: 'yes') }
        .to raise_error(Assinafy::ValidationError, /cancel_previous_links/)
    end

    it 'rejects names and addresses longer than the API accepts' do
      expect { resource.create(full_name: 'x' * 256) }.to raise_error(Assinafy::ValidationError, /255/)
      expect { resource.create(full_name: 'Example', email: "#{'x' * 243}@example.com") }
        .to raise_error(Assinafy::ValidationError, /email/)
    end
  end

  describe 'participant workflow' do
    let(:query) { { 'signer-access-code' => 'code' } }
    let(:recipient) { { document_ids: %w[b a], full_name: 'Alex Lee', reason: 'New contact' } }

    it 'reads the role and approves with a body declaration using only the participant code' do
      workflow = { 'role' => 'approver', 'handoff' => nil }
      stub_request(:get, "#{base_url}/signers/workflow").with(query: query) do |request|
        without_workspace_auth?(request)
      end.to_return(api_envelope(workflow))
      expect(resource.workflow(signer_access_code: 'code')).to eq(workflow)

      [nil, false, true].each do |flag|
        body = { scrolled_to_end: flag }.compact
        url = "#{base_url}/signers/approve"
        approval = stub_request(:post, url).with(query: query, body: body.to_json) do |request|
          without_workspace_auth?(request)
        end.to_return(api_envelope([]))
        expect(resource.approve(signer_access_code: 'code', scrolled_to_end: flag)).to eq([])
        expect(approval).to have_been_requested.once
      end
    end

    it 'keeps pending document order and sends only the supplied contact channels' do
      [{ email: 'alex@example.com' }, { whatsapp_phone_number: '+5511999999999' }].each do |channel|
        body = recipient.merge(channel)
        stub_request(:post, "#{base_url}/signers/handoff").with(query: query, body: body) do |request|
          without_workspace_auth?(request)
        end.to_return(api_envelope([]))
        expect(resource.handoff(**body, signer_access_code: 'code')).to eq([])
      end
    end

    it 'refuses missing credentials, invalid declarations and invalid handoffs before sending' do
      expect { resource.workflow(signer_access_code: ' ') }.to raise_error(Assinafy::ValidationError)
      expect { resource.approve(signer_access_code: nil) }.to raise_error(Assinafy::ValidationError)
      expect { resource.approve(signer_access_code: 'code', scrolled_to_end: 1) }.to raise_error(Assinafy::ValidationError)
      valid = recipient.merge(signer_access_code: 'code', email: 'alex@example.com')
      [{ signer_access_code: '' }, { document_ids: [] }, { document_ids: %w[a a] }, { reason: 'x' * 256 },
       { full_name: ' ' }, { email: 'invalid' }, { email: nil }, { whatsapp_phone_number: 1 }].each do |bad|
        expect { resource.handoff(**valid, **bad) }.to raise_error(Assinafy::ValidationError)
      end
    end

    it 'surfaces a changed handoff scope without retrying the transfer' do
      request = stub_request(:post, "#{base_url}/signers/handoff")
                .with(query: query).to_return(api_envelope([], status: 409))
      expect { resource.handoff(**recipient, email: 'alex@example.com', signer_access_code: 'code') }
        .to raise_error(Assinafy::ApiError) { |error| expect(error.status_code).to eq(409) }
      expect(request).to have_been_requested.once
    end
  end

  describe 'biometric identity verification' do
    let(:url) { "#{base_url}/signers/identity-verification" }

    it 'reads nullable state using only the signer query credential' do
      state = { 'can_start' => true, 'status' => nil, 'url' => nil, 'expires_at' => nil, 'completed_at' => nil }
      stub_request(:get, url).with(query: { 'signer-access-code' => 'code' }) do |request|
        without_workspace_auth?(request)
      end.to_return(api_envelope(state))

      expect(resource.identity_verification(signer_access_code: 'code')).to eq(state)
    end

    it 'posts explicit consent and preserves the hosted bearer URL including its fragment' do
      session = { 'id' => 'verification', 'url' => 'https://verify.assinafy.com.br/c/session#t=placeholder',
                  'expires_at' => nil }
      stub_request(:post, url)
        .with(query: { 'signer-access-code' => 'code' }, body: { 'consent' => true }) do |request|
          without_workspace_auth?(request)
        end.to_return(api_envelope(session))

      expect(resource.start_identity_verification(consent: true, signer_access_code: 'code')).to eq(session)
    end

    it 'rejects missing, false or mistyped consent and invalid signer codes before sending' do
      [nil, false, 'true', 1].each do |consent|
        expect { resource.start_identity_verification(consent: consent, signer_access_code: 'code') }
          .to raise_error(Assinafy::ValidationError, /consent/)
      end
      [nil, '', ' ', 123].each do |code|
        expect { resource.identity_verification(signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
        expect { resource.start_identity_verification(consent: true, signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end
    end

    it 'surfaces an existing live session without retrying or replacing it' do
      stub_request(:post, url).with(query: { 'signer-access-code' => 'code' })
                              .to_return(json_response({ 'status' => 400, 'message' => 'Session already exists' },
                                                       status: 400))

      expect { resource.start_identity_verification(consent: true, signer_access_code: 'code') }
        .to raise_error(Assinafy::ApiError) { |error| expect(error.status_code).to eq(400) }
      expect(a_request(:post, url).with(query: { 'signer-access-code' => 'code' })).to have_been_made.once
    end
  end

  describe '#update' do
    it 'raises when signer ID is empty' do
      expect { resource.update('', { full_name: 'Test' }) }.to raise_error(Assinafy::ValidationError)
    end

    it 'sends the documented government_id field' do
      stub_request(:put, "#{base_url}/accounts/test-account/signers/signer-1")
        .with(body: hash_including('government_id' => '00000000000'))
        .to_return(api_envelope({ 'id' => 'signer-1' }))

      resource.update('signer-1', government_id: '00000000000')

      expect(
        a_request(:put, "#{base_url}/accounts/test-account/signers/signer-1")
          .with(body: hash_including('government_id' => '00000000000'))
      ).to have_been_made
    end

    it 'sends an explicit nil government_id to clear it' do
      stub_request(:put, "#{base_url}/accounts/test-account/signers/signer-1")
        .with(body: { 'government_id' => nil })
        .to_return(api_envelope({ 'id' => 'signer-1' }))

      resource.update('signer-1', government_id: nil)

      expect(
        a_request(:put, "#{base_url}/accounts/test-account/signers/signer-1").with(body: { 'government_id' => nil })
      ).to have_been_made
    end
  end

  describe '#delete' do
    it 'deletes the selected workspace contact and discards the empty payload' do
      stub_request(:delete, "#{base_url}/accounts/test-account/signers/contact")
        .with(headers: { 'X-Api-Key' => 'test-key' }).to_return(api_envelope([]))
      expect(resource.delete('contact')).to be_nil
    end

    it 'raises when signer ID is empty' do
      expect { resource.delete('') }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe '#create' do
    it 'raises when no account ID is available' do
      r = described_class.new(connection)
      expect do
        r.create(full_name: 'Test', email: 'test@example.com')
      end.to raise_error(Assinafy::ValidationError)
    end

    it 'rejects an invalid email' do
      expect do
        resource.create(full_name: 'Test', email: 'not-an-email')
      end.to raise_error(Assinafy::ValidationError)
    end

    it 'uses custom account_id when provided' do
      stub_request(:post, "#{base_url}/accounts/custom-account/signers")
        .to_return(api_envelope({ 'id' => '123' }))

      resource.create({ full_name: 'Test', email: 'test@example.com' }, 'custom-account')

      expect(a_request(:post, "#{base_url}/accounts/custom-account/signers")).to have_been_made
    end

    it 'uses default account_id when custom not provided' do
      stub_request(:post, "#{base_url}/accounts/test-account/signers")
        .to_return(api_envelope({ 'id' => '123' }))

      resource.create(full_name: 'Test', email: 'test@example.com')

      expect(a_request(:post, "#{base_url}/accounts/test-account/signers")).to have_been_made
    end

    it 'maps phone to whatsapp_phone_number in the request body' do
      stub_request(:post, "#{base_url}/accounts/test-account/signers")
        .to_return(api_envelope({ 'id' => '123' }))

      resource.create(full_name: 'John', email: 'john@example.com', phone: '+5548999990000')

      expect(
        a_request(:post, "#{base_url}/accounts/test-account/signers")
          .with(body: hash_including(
            'full_name'             => 'John',
            'email'                 => 'john@example.com',
            'whatsapp_phone_number' => '+5548999990000'
          ))
      ).to have_been_made
    end
  end

  describe '#validate_create!' do
    it 'normalizes a valid create payload without sending a request' do
      result = resource.validate_create!(
        full_name: 'Example Signer', email: 'signer@example.test', phone: '+15555550100'
      )

      expect(result).to eq(
        'full_name'             => 'Example Signer',
        'email'                 => 'signer@example.test',
        'whatsapp_phone_number' => '+15555550100'
      )
      expect(a_request(:any, /\A#{Regexp.escape(base_url)}/)).not_to have_been_made
    end

    it 'applies the same required-name validation as create' do
      expect { resource.validate_create!(email: 'signer@example.test') }
        .to raise_error(Assinafy::ValidationError, /full_name/)
    end

    it 'rejects non-String signer fields without sending a request' do
      malformed = [
        { full_name: false },
        { full_name: 123 },
        { full_name: 'Signer', email: false },
        { full_name: 'Signer', email: 123 },
        { full_name: 'Signer', phone: 123 }
      ]

      malformed.each do |payload|
        expect { resource.validate_create!(payload) }.to raise_error(Assinafy::ValidationError)
      end
      expect(a_request(:any, /\A#{Regexp.escape(base_url)}/)).not_to have_been_made
    end
  end

  describe '#get' do
    it 'raises when signer ID is empty' do
      expect { resource.get('') }.to raise_error(Assinafy::ValidationError)
    end

    it 'fetches a signer by ID and returns the unwrapped data' do
      stub_request(:get, "#{base_url}/accounts/test-account/signers/sig-1")
        .to_return(api_envelope({ 'id' => 'sig-1', 'full_name' => 'John' }))

      result = resource.get('sig-1')

      expect(a_request(:get, "#{base_url}/accounts/test-account/signers/sig-1")).to have_been_made
      expect(result['id']).to eq('sig-1')
    end
  end

  describe '#self_data' do
    it 'uses signer-access-code as a query parameter' do
      stub_request(:get, "#{base_url}/signers/self")
        .with(query: hash_including('signer-access-code' => 'code'))
        .to_return(api_envelope({ 'id' => 'signer' }))

      result = resource.self_data(signer_access_code: 'code')

      expect(
        a_request(:get, "#{base_url}/signers/self")
          .with(query: hash_including('signer-access-code' => 'code')) do |request|
            without_workspace_auth?(request)
          end
      ).to have_been_made
      expect(result['id']).to eq('signer')
    end

    it 'rejects nil and blank signer access codes before sending a request' do
      [nil, '  '].each do |code|
        expect { resource.self_data(signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end

      expect(a_request(:get, "#{base_url}/signers/self")).not_to have_been_made
    end
  end

  describe '#accept_terms' do
    it 'sends signer-access-code as the documented query parameter and handles no-data success' do
      stub_request(:put, "#{base_url}/signers/accept-terms")
        .with(query: hash_including('signer-access-code' => 'code')) { |request| request.body.to_s.empty? }
        .to_return(json_response({ 'status' => 200, 'message' => 'Terms accepted' }))

      expect(resource.accept_terms(signer_access_code: 'code')).to be_nil

      expect(
        a_request(:put, "#{base_url}/signers/accept-terms")
          .with(query: hash_including('signer-access-code' => 'code')) do |request|
            request.body.to_s.empty? && without_workspace_auth?(request)
          end
      ).to have_been_made
    end

    it 'rejects nil and blank signer access codes before sending a request' do
      [nil, '  '].each do |code|
        expect { resource.accept_terms(signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end

      expect(a_request(:put, "#{base_url}/signers/accept-terms")).not_to have_been_made
    end
  end

  describe '#stop_reminders' do
    it 'uses only the signer access code and returns the documented empty Array' do
      path = "#{base_url}/signers/stop-reminders"
      stub_request(:put, path).with(query: { 'signer-access-code' => 'code' }) do |request|
        request.body.to_s.empty? && without_workspace_auth?(request)
      end.to_return(api_envelope([]))

      expect(resource.stop_reminders(signer_access_code: 'code')).to eq([])
    end

    it 'rejects nil and blank signer access codes before sending a request' do
      [nil, '  '].each do |code|
        expect { resource.stop_reminders(signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end

      expect(a_request(:put, "#{base_url}/signers/stop-reminders")).not_to have_been_made
    end
  end

  describe '#verify_email' do
    it 'sends the access code and OTP in their documented locations and handles no-data success' do
      stub_request(:post, "#{base_url}/verify")
        .with(query: hash_including('signer-access-code' => 'code'), body: { 'verification-code' => '123456' })
        .to_return(json_response({ 'status' => 200, 'message' => 'Code verified successfully' }))

      expect(resource.verify_email(verification_code: '123456', signer_access_code: 'code')).to be_nil

      expect(
        a_request(:post, "#{base_url}/verify")
          .with(query: hash_including('signer-access-code' => 'code'),
                body:  { 'verification-code' => '123456' }) { |request| without_workspace_auth?(request) }
      ).to have_been_made
    end

    it 'rejects nil and blank signer access codes before sending a request' do
      [nil, '  '].each do |code|
        expect { resource.verify_email(verification_code: '123456', signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end

      expect(a_request(:post, "#{base_url}/verify")).not_to have_been_made
    end

    it 'rejects a missing, blank, or non-String verification code before sending a request' do
      [nil, ' ', 123].each do |verification_code|
        expect do
          resource.verify_email(verification_code: verification_code, signer_access_code: 'code')
        end.to raise_error(Assinafy::ValidationError, /Verification code/)
      end

      expect(a_request(:post, "#{base_url}/verify")).not_to have_been_made
    end
  end

  describe '#confirm_data' do
    it 'puts signer data with signer-access-code query parameter' do
      stub_request(:put, "#{base_url}/documents/doc/signers/confirm-data")
        .with(query: hash_including('signer-access-code' => 'code'))
        .to_return(api_envelope({}))

      resource.confirm_data('doc', { has_accepted_terms: true }, signer_access_code: 'code')

      expect(
        a_request(:put, "#{base_url}/documents/doc/signers/confirm-data")
          .with(
            query: hash_including('signer-access-code' => 'code'),
            body:  hash_including('has_accepted_terms' => true)
          ) { |request| without_workspace_auth?(request) }
      ).to have_been_made
    end

    it 'rejects nil and blank signer access codes before sending a request' do
      [nil, '  '].each do |code|
        expect { resource.confirm_data('doc', {}, signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end

      expect(a_request(:put, "#{base_url}/documents/doc/signers/confirm-data")).not_to have_been_made
    end

    it 'sends only the fields the API reads, resolving the phone alias' do
      stub_request(:put, "#{base_url}/documents/doc/signers/confirm-data")
        .with(query: { 'signer-access-code' => 'code' },
              body:  { 'email' => 'signer@example.com', 'whatsapp_phone_number' => '+5511999999999' }.to_json)
        .to_return(json_response({ 'status' => 200, 'message' => 'Confirmed' }))

      payload = { full_name: 123, government_id: false, email: 'signer@example.com', phone: '+5511999999999' }
      expect(resource.confirm_data('doc', payload, signer_access_code: 'code')).to be_nil
    end

    it 'rejects malformed documented fields before sending a request' do
      [{ whatsapp_phone_number: 123 }, { email: 'invalid' }, { has_accepted_terms: 'yes' }].each do |payload|
        expect { resource.confirm_data('doc', payload, signer_access_code: 'code') }
          .to raise_error(Assinafy::ValidationError)
      end

      expect(a_request(:put, "#{base_url}/documents/doc/signers/confirm-data")).not_to have_been_made
    end
  end

  describe '#upload_signature' do
    it 'posts raw bytes with Content-Type and type + signer-access-code query params' do
      stub_request(:post, "#{base_url}/signature")
        .with(query: hash_including('signer-access-code' => 'code', 'type' => 'signature'))
        .to_return(api_envelope([]))

      result = resource.upload_signature('rawbytes', signer_access_code: 'code', content_type: 'image/png')

      expect(
        a_request(:post, "#{base_url}/signature")
          .with(
            query:   hash_including('signer-access-code' => 'code', 'type' => 'signature'),
            body:    'rawbytes',
            headers: { 'Content-Type' => 'image/png' }
          ) { |request| without_workspace_auth?(request) }
      ).to have_been_made
      expect(result).to eq([])
    end

    it 'posts JPEG bytes untouched with their content type' do
      jpeg = "\xFF\xD8\xFF\xE0binary".b
      stub_request(:post, "#{base_url}/signature")
        .with(query: { 'signer-access-code' => 'code', 'type' => 'initial' }, body: jpeg,
              headers: { 'Content-Type' => 'image/jpeg' }) { |request| without_workspace_auth?(request) }
        .to_return(api_envelope([]))

      result = resource.upload_signature(jpeg, signer_access_code: 'code', type: 'initial', content_type: 'image/jpeg')

      expect(result).to eq([])
    end

    it 'returns nil for the official no-data success envelope' do
      stub_request(:post, "#{base_url}/signature")
        .with(query: hash_including('signer-access-code' => 'code', 'type' => 'signature'))
        .to_return(json_response({ 'status' => 200, 'message' => 'Signature saved' }))

      expect(resource.upload_signature('rawbytes', signer_access_code: 'code')).to be_nil
    end

    it 'rejects nil and blank signer access codes before sending a request' do
      [nil, '  '].each do |code|
        expect { resource.upload_signature('rawbytes', signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end

      expect(a_request(:post, "#{base_url}/signature")).not_to have_been_made
    end

    it 'rejects an empty or non-String signature body before sending a request' do
      [nil, '', []].each do |content|
        expect { resource.upload_signature(content, signer_access_code: 'code') }
          .to raise_error(Assinafy::ValidationError, /Signature content/)
      end

      expect(a_request(:post, "#{base_url}/signature")).not_to have_been_made
    end

    it 'rejects unsupported content types and non-boolean reuse values before sending a request' do
      expect do
        resource.upload_signature('rawbytes', signer_access_code: 'code', content_type: 'image/gif')
      end.to raise_error(Assinafy::ValidationError, %r{image/png, image/jpeg})
      expect do
        resource.upload_signature('rawbytes', signer_access_code: 'code', reuse: 'true')
      end.to raise_error(Assinafy::ValidationError, /reuse/)

      expect(a_request(:post, "#{base_url}/signature")).not_to have_been_made
    end
  end

  describe '#download_signature' do
    it 'gets the typed signature path and returns the raw binary bytes' do
      stub_request(:get, "#{base_url}/signature/initial")
        .with(query: hash_including('signer-access-code' => 'code'))
        .to_return(status: 200, body: 'PNGBYTES', headers: { 'Content-Type' => 'image/png' })

      result = resource.download_signature(signer_access_code: 'code', type: 'initial')

      expect(
        a_request(:get, "#{base_url}/signature/initial")
          .with(query: hash_including('signer-access-code' => 'code')) do |request|
            without_workspace_auth?(request)
          end
      ).to have_been_made
      expect(result).to eq('PNGBYTES')
      expect(result.encoding).to eq(Encoding::ASCII_8BIT)
    end

    it 'rejects nil and blank signer access codes before sending a request' do
      [nil, '  '].each do |code|
        expect { resource.download_signature(signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end

      expect(a_request(:get, %r{/signature/})).not_to have_been_made
    end
  end

  describe '#list' do
    it 'passes search via query params' do
      stub_request(:get, "#{base_url}/accounts/test-account/signers")
        .with(query: hash_including('search' => 'john@example.com'))
        .to_return(api_envelope([]))

      resource.list(search: 'john@example.com')

      expect(
        a_request(:get, "#{base_url}/accounts/test-account/signers")
          .with(query: hash_including('search' => 'john@example.com'))
      ).to have_been_made
    end

    it 'returns meta parsed from X-Pagination-* response headers' do
      stub_request(:get, "#{base_url}/accounts/test-account/signers")
        .with(query: hash_including('page' => '2'))
        .to_return(
          api_envelope([]).merge(
            headers: {
              'Content-Type'              => 'application/json',
              'x-pagination-current-page' => '2',
              'x-pagination-per-page'     => '20',
              'x-pagination-total-count'  => '45',
              'x-pagination-page-count'   => '3'
            }
          )
        )

      result = resource.list(page: 2)

      expect(result[:meta]).to eq(
        { current_page: 2, per_page: 20, total: 45, last_page: 3 }
      )
    end
  end

  describe '#find_by_email' do
    it 'returns nil when no signer matches' do
      stub_request(:get, "#{base_url}/accounts/test-account/signers")
        .with(query: hash_including('search' => 'nobody@example.com'))
        .to_return(api_envelope([]))

      expect(resource.find_by_email('nobody@example.com')).to be_nil
    end

    it 'propagates a list endpoint 404 instead of treating it as no match' do
      stub_request(:get, "#{base_url}/accounts/test-account/signers")
        .with(query: hash_including('search' => 'nobody@example.com'))
        .to_return(json_response({ 'status' => 404, 'message' => 'Account not found' }, status: 404))

      expect { resource.find_by_email('nobody@example.com') }
        .to raise_error(Assinafy::ApiError) { |error| expect(error.status_code).to eq(404) }
    end

    it 'requests per-page 50 and returns the matching signer (case-insensitive)' do
      stub_request(:get, "#{base_url}/accounts/test-account/signers")
        .with(query: hash_including('search' => 'john@example.com', 'per-page' => '50'))
        .to_return(api_envelope([{ 'id' => '1', 'full_name' => 'John', 'email' => 'JOHN@EXAMPLE.COM' }]))

      result = resource.find_by_email('john@example.com')

      expect(
        a_request(:get, "#{base_url}/accounts/test-account/signers")
          .with(query: hash_including('search' => 'john@example.com', 'per-page' => '50'))
      ).to have_been_made
      expect(result['id']).to eq('1')
    end

    it 'walks subsequent result pages' do
      first_page = api_envelope([]).merge(
        headers: {
          'Content-Type'              => 'application/json',
          'x-pagination-current-page' => '1',
          'x-pagination-page-count'   => '2'
        }
      )
      second_page = api_envelope([{ 'id' => '2', 'email' => 'JOHN@EXAMPLE.COM' }])
      stub_request(:get, "#{base_url}/accounts/test-account/signers")
        .with(query: hash_including('page' => '1')).to_return(first_page)
      stub_request(:get, "#{base_url}/accounts/test-account/signers")
        .with(query: hash_including('page' => '2')).to_return(second_page)

      expect(resource.find_by_email('john@example.com')['id']).to eq('2')
    end

    it 'stops at the requested last page even if response current-page metadata is stale' do
      stale_meta = {
        'Content-Type'              => 'application/json',
        'x-pagination-current-page' => '1',
        'x-pagination-page-count'   => '2'
      }
      stub_request(:get, "#{base_url}/accounts/test-account/signers")
        .with(query: hash_including('page' => '1')).to_return(api_envelope([]).merge(headers: stale_meta))
      stub_request(:get, "#{base_url}/accounts/test-account/signers")
        .with(query: hash_including('page' => '2')).to_return(api_envelope([]).merge(headers: stale_meta))

      expect(resource.find_by_email('john@example.com')).to be_nil
      expect(
        a_request(:get, "#{base_url}/accounts/test-account/signers").with(query: hash_including('page' => '1'))
      ).to have_been_made.once
      expect(
        a_request(:get, "#{base_url}/accounts/test-account/signers").with(query: hash_including('page' => '2'))
      ).to have_been_made.once
      expect(
        a_request(:get, "#{base_url}/accounts/test-account/signers").with(query: hash_including('page' => '3'))
      ).not_to have_been_made
    end
  end

  describe '#create government_id' do
    it 'sends government_id so certificate signers need no follow-up update' do
      stub_request(:post, "#{base_url}/accounts/test-account/signers")
        .with(body: { 'full_name' => 'Signer', 'government_id' => '52998224725' })
        .to_return(api_envelope({ 'id' => 'signer-1' }))

      expect(resource.create(full_name: 'Signer', government_id: '52998224725')).to eq('id' => 'signer-1')
    end
  end

  describe 'signer response contracts and branding' do
    it 'returns the accepted-terms profile and the empty verification result' do
      profile = { 'full_name' => 'Example Signer', 'email' => nil, 'has_accepted_terms' => true }
      stub_request(:put, "#{base_url}/signers/accept-terms")
        .with(query: { 'signer-access-code' => 'code' }).to_return(api_envelope(profile))
      stub_request(:post, "#{base_url}/verify")
        .with(query: { 'signer-access-code' => 'code' }).to_return(api_envelope([]))

      expect(resource.accept_terms(signer_access_code: 'code')).to eq(profile)
      expect(resource.verify_email(verification_code: '123456', signer_access_code: 'code')).to eq([])
    end

    it 'confirms WhatsApp contact and terms with the documented empty result' do
      body = { 'whatsapp_phone_number' => '+15555550100', 'has_accepted_terms' => true }
      stub_request(:put, "#{base_url}/documents/doc/signers/confirm-data")
        .with(query: { 'signer-access-code' => 'code' }, body: body).to_return(api_envelope([]))

      expect(resource.confirm_data('doc', body, signer_access_code: 'code')).to eq([])
      expect { resource.confirm_data('doc', { has_accepted_terms: 'true' }, signer_access_code: 'code') }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.confirm_data('doc', { whatsapp_phone_number: [] }, signer_access_code: 'code') }
        .to raise_error(Assinafy::ValidationError)
    end

    it 'fetches theme and binary logo with signer-only authentication' do
      stub_request(:get, "#{base_url}/sign/theme").with(query: { 'signer-access-code' => 'code' }) do |request|
        without_workspace_auth?(request)
      end.to_return(api_envelope({ 'account_name' => 'Example Workspace', 'logo' => nil }))
      stub_request(:get, "#{base_url}/sign/logo").with(query: { 'signer-access-code' => 'code' }) do |request|
        without_workspace_auth?(request)
      end.to_return(status: 200, body: 'PNG', headers: { 'Content-Type' => 'image/png' })

      expect(resource.theme(signer_access_code: 'code')).to include('account_name' => 'Example Workspace')
      expect(resource.download_logo(signer_access_code: 'code')).to eq('PNG')
      expect { resource.theme(signer_access_code: nil) }.to raise_error(Assinafy::ValidationError)
      expect { resource.download_logo(signer_access_code: '') }.to raise_error(Assinafy::ValidationError)
    end
  end

  it 'clears the phone alias with an explicit null' do
    stub_request(:put, "#{base_url}/accounts/test-account/signers/signer-1")
      .with(body: { 'whatsapp_phone_number' => nil }).to_return(api_envelope({ id: 'signer-1' }))

    expect(resource.update('signer-1', phone: nil)).to eq('id' => 'signer-1')
  end

  it 'lets an explicit canonical key win over its alias on update' do
    stub_request(:put, "#{base_url}/accounts/test-account/signers/signer-1")
      .with(body: { 'full_name' => 'Canonical', 'whatsapp_phone_number' => nil }.to_json)
      .to_return(api_envelope({ id: 'signer-1' }))

    payload = { full_name: 'Canonical', name: 'Alias', whatsapp_phone_number: nil, phone: '+5511999999999' }
    expect(resource.update('signer-1', payload)).to eq('id' => 'signer-1')
  end

  it 'clears contact fields explicitly without changing omitted fields' do
    [nil, ''].each do |empty|
      payload = { email: empty, whatsapp_phone_number: empty, government_id: empty }
      stub_request(:put, "#{base_url}/accounts/test-account/signers/signer-1")
        .with(body: payload.to_json).to_return(api_envelope({ id: 'signer-1' }))
      expect(resource.update('signer-1', payload)).to eq('id' => 'signer-1')
    end
    expect { resource.update('signer-1', full_name: nil) }.to raise_error(Assinafy::ValidationError)
    expect { resource.create(full_name: 'Example', email: '') }.to raise_error(Assinafy::ValidationError)
  end

  describe '#set_language' do
    it 'uses only the signer query credential and returns the saved language' do
      stub_request(:put, "#{base_url}/signers/language")
        .with(query: { 'signer-access-code' => 'code' }, body: { language: 'en-US' }) do |request|
          without_workspace_auth?(request)
        end.to_return(api_envelope({ 'language' => 'en' }))

      expect(resource.set_language('en-US', signer_access_code: 'code')).to eq('language' => 'en')
    end

    it 'requires a supported language and a signer code' do
      expect { resource.set_language('fr', signer_access_code: 'code') }.to raise_error(Assinafy::ValidationError)
      expect { resource.set_language('pt-BR', signer_access_code: ' ') }.to raise_error(Assinafy::ValidationError)
    end
  end
end
