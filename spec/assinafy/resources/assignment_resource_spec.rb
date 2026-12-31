# frozen_string_literal: true

RSpec.describe Assinafy::Resources::AssignmentResource do
  let(:base_url) { 'https://api.assinafy.com.br/v1' }
  let(:connection) { build_test_connection(base_url) }

  describe 'approvals and transfers' do
    let(:resource) { described_class.new(connection) }
    let(:path) { "#{base_url}/documents/doc/signers/original/replacement" }
    let(:change) { { document_ids: %w[doc other], replacement_signer_id: 'new', reason: 'New contact' } }

    it 'prices and sends the same approvers and handoff flag, including false' do
      url = "#{base_url}/documents/doc/assignments"
      reviewers = [{ id: 'first' }, { 'id' => 'second', 'verification_method' => 'Whatsapp' }]
      [true, false].each do |flag|
        payload = { method: 'virtual', signers: [{ id: 's' }], approvers: reviewers, allow_handoff: flag }
        stub_request(:post, "#{url}/estimate-cost").with(body: payload).to_return(api_envelope({ total_credits: 1 }))
        stub_request(:post, url).with(body: payload.merge(max_total_credits: 1)).to_return(api_envelope({ id: 'a' }))

        cost = resource.estimate_cost('doc', payload)
        expect(resource.create('doc', payload.merge(max_total_credits: cost.fetch('total_credits'))))
          .to eq('id' => 'a')
      end
    end

    it 'validates reviewers independently of signing capacities and channels' do
      ['reviewer', [nil], [{}], [{ id: 'a' }, { id: 'A' }], [{ id: 's' }], [{ id: 'a', step: 1 }],
       [{ id: 'a', verification_method: 'DigitalCertificate' }]].each do |bad|
        expect { resource.estimate_cost('doc', signers: ['s'], approvers: bad) }
          .to raise_error(Assinafy::ValidationError)
      end
      expect { resource.create('doc', signers: ['s'], allow_handoff: 1) }.to raise_error(Assinafy::ValidationError)
    end

    it 'keeps inferred collect signers separate from approvers' do
      field = { signer_id: 's', field_id: 'signature',
                display_settings: { left: 0, top: 0, width: 10, height: 10, fontSize: 8 } }
      payload = { method: 'collect', entries: [{ page_id: 'page', fields: [field] }], approvers: [{ id: 'S' }] }
      expect { resource.create('doc', payload) }.to raise_error(Assinafy::ValidationError, /distinct/)
    end

    it 'previews and replaces with workspace credentials, ordered document IDs and a zero ceiling' do
      auth = { 'X-Api-Key' => 'test-key' }
      documents = [{ id: 'doc' }, { id: 'other' }]
      stub_request(:get, path).with(headers: auth).to_return(api_envelope({ documents: documents }))
      preview = resource.replacement_preview('doc', 'original')
      body = { document_ids: %w[doc other], signer_id: 'new', reason: 'New contact', max_total_credits: 0 }
      stub_request(:post, path).with(headers: auth, body: body).to_return(api_envelope([]))
      result = resource.replace_signer('doc', 'original', document_ids: preview.fetch('documents').map { |d| d['id'] },
                                       replacement_signer_id: 'new', reason: 'New contact', max_total_credits: 0)
      expect(result).to eq([])
    end

    it 'preserves a stale preview conflict and does not resubmit' do
      request = stub_request(:post, path)
                .with(body: { document_ids: %w[doc other], signer_id: 'new', reason: 'New contact' })
                .to_return(api_envelope([], status: 409))
      expect { resource.replace_signer('doc', 'original', **change) }
        .to raise_error(Assinafy::ApiError) { |error| expect(error.status_code).to eq(409) }
      expect(request).to have_been_requested.once
    end

    it 'rejects invalid paths, pending IDs, replacement, reason and ceiling locally' do
      expect { resource.replacement_preview('..', 's') }.to raise_error(Assinafy::ValidationError)
      expect { resource.replace_signer('doc', '/', **change) }.to raise_error(Assinafy::ValidationError)
      [{ document_ids: [] }, { document_ids: ['..'] }, { document_ids: %w[a a] }, { replacement_signer_id: '' },
       { reason: ' ' }, { reason: 'á' * 256 }, { max_total_credits: -1 }].each do |bad|
        expect { resource.replace_signer('doc', 's', **change, **bad) }.to raise_error(Assinafy::ValidationError)
      end
    end
  end

  describe '#list' do
    it 'GETs /assignments with the camelCase accountId query param' do
      resource = described_class.new(connection, 'acc')
      stub_request(:get, "#{base_url}/assignments")
        .with(query: hash_including('accountId' => 'acc'))
        .to_return(api_envelope([{ 'id' => 'asg-1', 'method' => 'virtual' }]))

      result = resource.list
      expect(result[:data].first['id']).to eq('asg-1')
      expect(
        a_request(:get, "#{base_url}/assignments").with(query: hash_including('accountId' => 'acc'))
      ).to have_been_made
    end

    it 'allows OAuth to infer its workspace while API keys still need an account' do
      expect { described_class.new(connection).list }.to raise_error(Assinafy::ValidationError, /Account ID/)
      client = Assinafy::Client.new(token: 'oauth-token')
      stub_request(:get, "#{base_url}/assignments")
        .with(query: {}, headers: { 'Authorization' => 'Bearer oauth-token' }).to_return(api_envelope([]))

      expect(client.assignments.list).to eq(data: [])
    end

    it 'rejects non-Hash query parameters before making a request' do
      resource = described_class.new(connection, 'acc')

      expect { resource.list([]) }.to raise_error(Assinafy::ValidationError, /query parameters/)
      expect(a_request(:get, "#{base_url}/assignments")).not_to have_been_made
    end
  end

  describe '.build_payload' do
    it 'rejects invalid payloads and methods' do
      expect { described_class.build_payload(signers: [false]) }.to raise_error(Assinafy::ValidationError)
      expect { described_class.build_payload([]) }.to raise_error(Assinafy::ValidationError)
      expect do
        described_class.build_payload(method: 'typo', signers: ['s1'])
      end.to raise_error(Assinafy::ValidationError)
    end

    it 'rejects repeated contacts regardless of case, trailing spaces or ID spelling' do
      ['a', 'A', 'a '].each do |id|
        expect { described_class.build_payload(signers: ['a', { signer_id: id }]) }
          .to raise_error(Assinafy::ValidationError, /distinct/)
      end
    end

    context 'when one contact signs in two capacities' do
      let(:pair) { %w[Party Witness].map { |capacity| { id: 's', sign_as: capacity } } }

      it 'keeps both items and counts the contact once in its certificate step' do
        signers = pair.map { |ref| ref.merge(verification_method: 'DigitalCertificate', step: 1) }
        body = described_class.build_payload(signers: signers)
        expect(body['signers']).to eq(signers.map { |ref| ref.transform_keys(&:to_s) })
      end

      it 'prices the same two IDs and capacities it sends to creation' do
        path = "#{base_url}/documents/doc/assignments"
        payload = { method: 'virtual', signers: pair, require_scroll_to_end: true }
        stub_request(:post, "#{path}/estimate-cost").with(body: payload.except(:require_scroll_to_end))
                                                    .to_return(api_envelope({ 'total_credits' => 0 }))
        stub_request(:post, path).with(body: payload).to_return(api_envelope({ 'id' => 'asg' }))

        resource = described_class.new(connection, 'acc')
        expect(resource.estimate_cost('doc', payload)).to eq('total_credits' => 0)
        expect(resource.create('doc', payload)).to eq('id' => 'asg')
      end

      it 'rejects ambiguous contact IDs, missing, repeated or conflicting capacities and extra entries' do
        [{ id: 'S' }, { id: 's ' }, { sign_as: nil }, { sign_as: 'Party' }, { step: 1 },
         { embedded: true }, { verification_method: 'Whatsapp' }, { notification_methods: ['Whatsapp'] }].each do |bad|
          expect { described_class.build_payload(signers: [pair.first, pair.last.merge(bad)]) }
            .to raise_error(Assinafy::ValidationError)
        end
        expect { described_class.build_payload(signers: pair + [{ id: 's', sign_as: 'Sign' }]) }
          .to raise_error(Assinafy::ValidationError)
      end

      it 'requires all fields of that contact to name one of the two capacities and covers both' do
        field = { signer_id: 's', field_id: 'signature',
                  display_settings: { left: 0, top: 0, width: 20, height: 10, fontSize: 8 } }
        build = lambda do |*capacities|
          fields = capacities.map { |capacity| field.merge(sign_as: capacity) }
          described_class.build_payload(method: 'collect', signers: pair, entries: [{ page_id: 'p', fields: fields }])
        end
        expect(build.call('Party', 'Witness')['entries'].first['fields'].last['sign_as']).to eq('Witness')
        [%w[Party Party], %w[Party Sign], ['Party', nil], ['Party', 'Witness', nil]].each do |values|
          expect { build.call(*values) }.to raise_error(Assinafy::ValidationError)
        end
      end
    end

    it 'rejects a non-String message or a Unix deadline in the past' do
      expect do
        described_class.build_payload(signers: %w[s1], message: 123)
      end.to raise_error(Assinafy::ValidationError, /message must be a String/)

      expect do
        described_class.build_payload(signers: %w[s1], expires_at: 20_261_231)
      end.to raise_error(Assinafy::ValidationError, /expires_at/)
    end

    it 'rejects copy receivers that are not an Array of non-empty signer IDs' do
      ['not-an-array', [{ id: 'x' }], [''], [nil]].each do |receivers|
        expect do
          described_class.build_payload(signers: %w[s1], copy_receivers: receivers)
        end.to raise_error(Assinafy::ValidationError, /copy_receiver_ids/)
      end
    end

    it 'keeps well-formed optional fields' do
      body = described_class.build_payload(
        signers: %w[s1], message: 'Please sign',
        expires_at: '2099-12-31T23:59:00Z', copy_receivers: %w[cc1], reminder: 'weekly'
      )

      expect(body).to include(
        'message' => 'Please sign', 'expires_at' => '2099-12-31T23:59:00Z',
        'copy_receiver_ids' => %w[cc1], 'reminder' => 'weekly'
      )
    end

    it 'accepts the canonical copy receiver key and rejects unknown reminder cadences' do
      expect { described_class.build_payload(signers: ['s1'], copy_receiver_ids: false) }
        .to raise_error(Assinafy::ValidationError)
      body = described_class.build_payload(signers: ['s1'], copy_receiver_ids: ['cc1'], reminder: 'daily')

      expect(body).to include('copy_receiver_ids' => ['cc1'], 'reminder' => 'daily')
      expect { described_class.build_payload(signers: ['s1'], reminder: 'monthly') }
        .to raise_error(Assinafy::ValidationError, /reminder/)
    end

    it 'sends validated signer field placements in collect payloads' do
      display = { left: 0, top: 0, width: 100, height: 40, fontSize: 16 }
      entries = [{ page_id: 'p1', fields: [{ signer_id: 's1', field_id: 'f1', display_settings: display }] }]
      body = described_class.build_payload(method: 'collect', signers: ['s1'], entries: entries)

      expect(body['signers']).to eq([{ 'id' => 's1' }])
      expect(body['entries']).to eq(Assinafy::Utils.body_params({ entries: entries })['entries'])
    end

    it 'accepts a collect page without fields when every signer owns one elsewhere' do
      field = { signer_id: 's1', field_id: 'field',
                display_settings: { left: 0, top: 0, width: 100, height: 40, fontSize: 16 } }
      entries = [{ page_id: 'page-1', fields: [] }, { page_id: 'page-2', fields: [field] }]

      body = described_class.build_payload(method: 'collect', signers: ['s1'], entries: entries)

      expect(body['entries'].map { |entry| entry['fields'].length }).to eq([0, 1])
    end

    it 'rejects malformed collect fields and missing signer placements before sending' do
      display = { left: 0, top: 0, width: 100, height: 40, fontSize: 16 }
      field = { signer_id: 's1', field_id: 'field', display_settings: display }
      invalid = [nil, [], [{}], [{ page_id: 'page', fields: [] }], [{ page_id: 'page', fields: nil }],
                 [{ page_id: 'page', fields: [field.merge(signer_id: 'other')] }],
                 [{ page_id: 'page', fields: [field.merge(display_settings: display.merge(width: 0))] }]]
      invalid.each do |entries|
        expect { described_class.build_payload(method: 'collect', signers: ['s1'], entries: entries) }
          .to raise_error(Assinafy::ValidationError)
      end
      expect do
        described_class.build_payload(method: 'collect', signers: %w[s1 s2],
                                      entries: [{ page_id: 'page', fields: [field] }])
      end.to raise_error(Assinafy::ValidationError, /own at least one field/)
    end

    it 'normalises string signer ids into {id} hashes' do
      body = described_class.build_payload(signers: %w[a b])
      expect(body).to eq({ 'method' => 'virtual', 'signers' => [{ 'id' => 'a' }, { 'id' => 'b' }] })
    end

    it 'accepts legacy signer_ids payload' do
      expect(described_class.build_payload(signer_ids: ['a'])).to eq(
        { 'method' => 'virtual', 'signers' => [{ 'id' => 'a' }] }
      )
    end

    it 'accepts legacy signerIds payload' do
      expect(described_class.build_payload(signerIds: ['b'])).to eq(
        { 'method' => 'virtual', 'signers' => [{ 'id' => 'b' }] }
      )
    end

    it 'accepts objects with id or signer_id' do
      body = described_class.build_payload(signers: [{ id: 'a' }, { signer_id: 'b' }])
      expect(body['signers']).to eq([{ 'id' => 'a' }, { 'id' => 'b' }])
    end

    it 'preserves documented sequential signing steps' do
      body = described_class.build_payload(signers: [{ id: 'a', step: 1 }])
      expect(body['signers']).to eq([{ 'id' => 'a', 'step' => 1 }])
    end

    described_class::VERIFICATION_METHODS.each do |method|
      it "passes the #{method} verification method through" do
        body = described_class.build_payload(signers: [{ id: 'a', verification_method: method }])

        expect(body['signers']).to eq([{ 'id' => 'a', 'verification_method' => method }])
      end
    end

    %w[Email Whatsapp].each do |channel|
      it "allows biometric verification with #{channel} alongside another signer" do
        signer = { id: 'a', verification_method: 'IdDocumentFaceMatchBasic', notification_methods: [channel] }
        body = described_class.build_payload(signers: [signer, { id: 'b' }])

        expect(body['signers'].first).to eq(signer.transform_keys(&:to_s))
      end
    end

    it 'rejects multiple notification channels' do
      expect do
        described_class.build_payload(signers: [{ id: 'a', notification_methods: %w[Email Whatsapp] }])
      end.to raise_error(Assinafy::ValidationError, /exactly one/)
    end

    it 'pairs certificate signing with a WhatsApp notification' do
      body = described_class.build_payload(
        signers: [{ id: 'a', verification_method: 'DigitalCertificate',
                    notification_methods: ['Whatsapp'], step: 1 }]
      )

      expect(body['signers']).to eq(
        [{ 'id' => 'a', 'verification_method' => 'DigitalCertificate',
           'notification_methods' => ['Whatsapp'], 'step' => 1 }]
      )
    end

    # The API's enums are closed; catching a typo locally avoids a 422 that
    # arrives only after signers have already been created for the assignment.
    it 'rejects an unknown verification method' do
      expect { described_class.build_payload(signers: [{ id: 'a', verification_method: 'email' }]) }
        .to raise_error(Assinafy::ValidationError, /Email, Whatsapp, DigitalCertificate/)
    end

    it 'rejects an unknown notification channel' do
      expect { described_class.build_payload(signers: [{ id: 'a', notification_methods: ['SMS'] }]) }
        .to raise_error(Assinafy::ValidationError, /Email, Whatsapp/)
    end

    it 'rejects notification methods that are not an Array' do
      expect { described_class.build_payload(signers: [{ id: 'a', notification_methods: 'Email' }]) }
        .to raise_error(Assinafy::ValidationError, /non-empty Array/)
    end

    it 'rejects an empty notification methods Array' do
      expect { described_class.build_payload(signers: [{ id: 'a', notification_methods: [] }]) }
        .to raise_error(Assinafy::ValidationError, /non-empty Array/)
    end

    it 'rejects a non-positive signing step' do
      expect { described_class.build_payload(signers: [{ id: 'a', step: 0 }]) }
        .to raise_error(Assinafy::ValidationError, /positive Integer/)
    end

    it 'rejects a non-Integer signing step' do
      expect { described_class.build_payload(signers: [{ id: 'a', step: '1' }]) }
        .to raise_error(Assinafy::ValidationError, /positive Integer/)
    end

    it 'allows estimation payloads without signer ids when methods are supplied' do
      body = described_class.build_payload(
        { signers: [{ verification_method: 'Whatsapp' }, {}] },
        { allow_signers_without_id: true }
      )
      expect(body).to eq(
        { 'method' => 'virtual', 'signers' => [{ 'verification_method' => 'Whatsapp' }, {}] }
      )
    end

    it 'includes optional fields when provided' do
      body = described_class.build_payload(
        signers:        ['a'],
        message:        'hi',
        expires_at:     '2099-12-31T23:59:00Z',
        copy_receivers: ['c']
      )
      expect(body['message']).to        eq('hi')
      expect(body['expires_at']).to     eq('2099-12-31T23:59:00Z')
      expect(body['copy_receiver_ids']).to eq(['c'])
    end

    it 'omits nil/falsy optional fields' do
      body = described_class.build_payload(signers: ['a'])
      expect(body).not_to have_key('message')
      expect(body).not_to have_key('expires_at')
    end

    it 'raises ValidationError on empty signers array' do
      expect { described_class.build_payload(signers: []) }.to raise_error(Assinafy::ValidationError)
    end

    it 'preserves Unix deadlines and explicit no-expiration values' do
      [0, '', '0', '4000000000', 4_294_967_295].each do |value|
        expect(described_class.build_payload(signers: ['s'], expires_at: value)['expires_at']).to eq(value)
      end
      expect { described_class.build_payload(signers: ['s'], expires_at: 4_294_967_296) }
        .to raise_error(Assinafy::ValidationError)
    end

    it 'infers collect signers from valid fields and allows a subset to override the defaults' do
      fields = %w[a b].map do |id|
        { signer_id: id, field_id: 'signature',
          display_settings: { left: 0, top: 0, width: 20, height: 10, fontSize: 8 } }
      end
      payload = { method: 'collect', entries: [{ page_id: 'page', fields: fields }] }
      expect(described_class.build_payload(payload)).not_to have_key('signers')
      payload[:signers] = [{ id: 'a', verification_method: 'Email' }]
      expect(described_class.build_payload(payload)['signers'].size).to eq(1)
      payload[:signers].first[:step] = 1
      expect { described_class.build_payload(payload) }.to raise_error(Assinafy::ValidationError)
      fields.first[:signer_id] = ''
      expect { described_class.build_payload(payload.except(:signers)) }.to raise_error(Assinafy::ValidationError)
    end

    it 'rejects collect without any placed fields' do
      expect do
        described_class.build_payload(method: 'collect', entries: [{ page_id: 'page', fields: [] }])
      end.to raise_error(Assinafy::ValidationError, /at least one field/)
    end

    it 'raises ValidationError on invalid signer reference (empty hash without allow flag)' do
      expect { described_class.build_payload(signers: [{}]) }.to raise_error(Assinafy::ValidationError)
    end
  end

  describe '#create' do
    it 'sends the key only on creation and keeps the signature requirement out of pricing' do
      resource = described_class.new(connection)
      path = "#{base_url}/documents/doc/assignments"
      payload = { signers: ['s'], require_signature_image: false }.freeze
      body = { method: 'virtual', signers: [{ id: 's' }] }
      stub_request(:post, path).with(body:    body.merge(require_signature_image: false),
                                     headers: { 'Idempotency-Key' => 'send-1' }).to_return(api_envelope({ id: 'a' }))
      stub_request(:post, "#{path}/estimate-cost").with(body: body) do |req|
        !req.headers.key?('Idempotency-Key')
      end.to_return(api_envelope({ total_credits: 0 }))

      expect(resource.create('doc', payload, idempotency_key: 'send-1')).to eq('id' => 'a')
      expect(resource.create('doc', **payload, idempotency_key: 'send-1')).to eq('id' => 'a')
      expect(resource.estimate_cost('doc', payload)).to eq('total_credits' => 0)
      expect(connection.headers).not_to have_key('Idempotency-Key')
    end

    it 'keeps the image requirement on creation and surfaces missing images on both signing routes' do
      client = Assinafy::Client.new(api_key: 'test-key')
      body = { method: 'virtual', signers: [{ id: 's' }], require_signature_image: true }
      stub_request(:post, "#{base_url}/documents/doc/assignments")
        .with(body: body, headers: { 'Idempotency-Key' => 'send-1' }).to_return(api_envelope({ id: 'a' }))
      request = body.merge('idempotency_key' => 'send-1')
      assignment = client.assignments.create('doc', request)
      error = json_response({ status: 400, code: 'SignatureMissing' }, status: 400)
      query = { 'signer-access-code' => 'code' }
      stub_request(:post, "#{base_url}/documents/doc/assignments/a")
        .with(query: query, body: '[]') { |r| without_workspace_auth?(r) }.to_return(error)
      stub_request(:put, "#{base_url}/signers/documents/sign-multiple")
        .with(query: query, body: { document_ids: ['doc'] }) { |r| without_workspace_auth?(r) }.to_return(error)

      expect { client.assignments.sign('doc', assignment.fetch('id'), [], signer_access_code: 'code') }
        .to raise_error(Assinafy::ApiError) { |e| expect(e.error_code).to eq('SignatureMissing') }
      expect { client.signer_documents.sign_multiple(['doc'], signer_access_code: 'code') }
        .to raise_error(Assinafy::ApiError) { |e| expect(e.error_code).to eq('SignatureMissing') }
    end

    it 'hides signers on creation and pricing with the same local refusals' do
      resource = described_class.new(connection)
      body = { method: 'virtual', signers: [{ id: 's' }], hide_signers: true, hide_signer_count: true }
      path = "#{base_url}/documents/doc/assignments"
      stub_request(:post, path).with(body: body).to_return(api_envelope({ id: 'created' }))
      stub_request(:post, "#{path}/estimate-cost").with(body: body).to_return(api_envelope({ total_credits: 0 }))
      expect(resource.create('doc', body)).to eq('id' => 'created')
      expect(resource.estimate_cost('doc', body)).to eq('total_credits' => 0)

      certificate = [{ id: 's', verification_method: 'DigitalCertificate' }]
      [{ hide_signer_count: true }, { hide_signers: false, hide_signer_count: true }, { hide_signers: 'yes' },
       { hide_signers: true, signers: certificate }].each do |bad|
        %i[create estimate_cost].each do |call|
          expect { resource.public_send(call, 'doc', { signers: ['s'] }.merge(bad)) }
            .to raise_error(Assinafy::ValidationError, /hide_signer/)
        end
      end
    end

    it 'estimates a collect assignment without placements and checks overrides on anonymous ones' do
      resource = described_class.new(connection)
      body = { method: 'collect', signers: [{ verification_method: 'Email' }] }
      stub_request(:post, "#{base_url}/documents/doc/assignments/estimate-cost")
        .with(body: body).to_return(api_envelope({ total_credits: 0 }))
      expect(resource.estimate_cost('doc', body)).to eq('total_credits' => 0)

      entries = [{ page_id: 'p', fields: [{ signer_id: 's', field_id: 'f', field_required: 'no' }] }]
      expect { resource.estimate_cost('doc', body.merge(entries: entries)) }
        .to raise_error(Assinafy::ValidationError, /field_required/)
      [{ method: 'collect' }, { method: 'collect', signers: [] }].each do |empty|
        expect { resource.estimate_cost('doc', empty) }.to raise_error(Assinafy::ValidationError, /signer/)
      end
      expect { resource.create('doc', method: 'collect', signers: ['s']) }
        .to raise_error(Assinafy::ValidationError, /entries/)
    end

    it 'falls back to signer_ids beside an empty signers list and bounds the message' do
      expect(described_class.build_payload(signers: [], signer_ids: ['s'])['signers']).to eq([{ 'id' => 's' }])
      expect { described_class.build_payload(signers: ['s'], message: 'x' * 65_536) }
        .to raise_error(Assinafy::ValidationError, /65535/)
    end

    it 'overrides a field name and requirement for one document' do
      field = { field_id: 'f', signer_id: 's', field_name: 'Reference', field_required: false,
                display_settings: { left: 0, top: 0, width: 1, height: 1, fontSize: 1 } }
      entries = ->(changes) { [{ page_id: 'p', fields: [field.merge(changes)] }] }
      payload = described_class.build_payload(method: 'collect', entries: entries.call({}))
      expect(payload['entries'][0]['fields'][0]).to include('field_name' => 'Reference', 'field_required' => false)

      [{ field_name: 1 }, { field_name: 'x' * 256 }, { field_required: 'no' }].each do |bad|
        expect { described_class.build_payload(method: 'collect', entries: entries.call(bad)) }
          .to raise_error(Assinafy::ValidationError, /field_/)
      end
    end

    it 'validates the key and signature requirement before sending' do
      resource = described_class.new(connection)
      expect { resource.create('doc', signers: ['s'], idempotency_key: "first\nsecond") }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.create('doc', signers: ['s'], require_signature_image: 'false') }
        .to raise_error(Assinafy::ValidationError)
    end

    it 'keeps the conflict code and cost details without resubmitting an assignment' do
      resource = described_class.new(connection)
      body = { 'status' => 409, 'code' => 'CreditCeilingExceeded', 'total_credits' => 1.5, 'max_total_credits' => 1 }
      busy = { 'status' => 409, 'code' => 'IdempotencyKeyInUse' }
      request = stub_request(:post, "#{base_url}/documents/doc/assignments")
                .with(headers: { 'Idempotency-Key' => 'send-1' })
                .to_return(json_response(busy, status: 409), json_response(body, status: 409))
      [busy, body].each do |error|
        expect { resource.create('doc', { signers: ['s'], max_total_credits: 1 }, idempotency_key: 'send-1') }
          .to raise_error(Assinafy::ApiError) do |e|
            expect(e).to have_attributes(error_code: error['code'], response_data: error)
          end
      end
      expect(request).to have_been_requested.twice
    end

    it 'posts to /documents/{id}/assignments with normalised body' do
      stub_request(:post, "#{base_url}/documents/doc-1/assignments")
        .to_return(api_envelope({ 'id' => 'assignment-1' }))

      resource = described_class.new(connection, 'acc')
      result   = resource.create('doc-1', { signers: %w[s1 s2] })

      expect(result['id']).to eq('assignment-1')
      expect(
        a_request(:post, "#{base_url}/documents/doc-1/assignments")
          .with(body: { 'method' => 'virtual', 'signers' => [{ 'id' => 's1' }, { 'id' => 's2' }] })
      ).to have_been_made
    end

    it 'forwards automatic reminder cadence on creation' do
      path = "#{base_url}/documents/doc-1/assignments"
      stub_request(:post, path)
        .with(body: hash_including('reminder' => 'daily')).to_return(api_envelope({ 'id' => 'assignment-1' }))

      resource = described_class.new(connection, 'acc')
      expect(resource.create('doc-1', signers: ['s1'], reminder: 'daily')['id']).to eq('assignment-1')
    end

    it 'rejects a DigitalCertificate signer on a collect assignment before sending' do
      resource = described_class.new(connection, 'acc')

      expect do
        resource.create(
          'doc-1',
          method:  'collect',
          signers: [{ id: 's1', verification_method: 'DigitalCertificate' }],
          entries: [{ page_id: 'p1', fields: [] }]
        )
      end.to raise_error(Assinafy::ValidationError) { |error|
        expect(error.errors).to include(
          code:   described_class::DIGITAL_CERTIFICATE_REQUIRES_VIRTUAL,
          method: 'collect'
        )
      }
      expect(a_request(:post, "#{base_url}/documents/doc-1/assignments")).not_to have_been_made
    end
  end

  describe '#resend_notification' do
    it 'raises ValidationError when document ID is empty' do
      resource = described_class.new(connection, 'acc')
      expect { resource.resend_notification('', 'a', 's') }.to raise_error(Assinafy::ValidationError)
    end

    it 'raises ValidationError when assignment ID is empty' do
      resource = described_class.new(connection, 'acc')
      expect { resource.resend_notification('d', '', 's') }.to raise_error(Assinafy::ValidationError)
    end

    it 'raises ValidationError when signer ID is empty' do
      resource = described_class.new(connection, 'acc')
      expect { resource.resend_notification('d', 'a', '') }.to raise_error(Assinafy::ValidationError)
    end

    it 'puts to the documented signer resend endpoint' do
      path = "#{base_url}/documents/doc/assignments/asg/signers/sig/resend"
      stub_request(:put, path).to_return(api_envelope({ 'is_sent' => true }))

      resource = described_class.new(connection, 'acc')
      result   = resource.resend_notification('doc', 'asg', 'sig')

      expect(result['is_sent']).to be(true)
      expect(a_request(:put, path)).to have_been_made
    end
  end

  describe '#estimate_resend_cost' do
    it 'posts to the signer estimate-resend-cost endpoint' do
      path = "#{base_url}/documents/doc/assignments/asg/signers/sig/estimate-resend-cost"
      stub_request(:post, path).to_return(api_envelope({ 'total' => 0.2 }))

      resource = described_class.new(connection, 'acc')
      result   = resource.estimate_resend_cost('doc', 'asg', 'sig')

      expect(result['total']).to eq(0.2)
      expect(a_request(:post, path)).to have_been_made
    end
  end

  describe '#reset_expiration' do
    it 'passes Unix seconds and explicit clearing values through unchanged' do
      resource = described_class.new(connection, 'acc')
      [4_000_000_000, '4000000000', 0, '0', ''].each do |value|
        stub_request(:put, "#{base_url}/documents/doc/assignments/asg/reset-expiration")
          .with(body: { expires_at: value }.to_json).to_return(api_envelope({ id: 'asg' }))
        expect(resource.reset_expiration('doc', 'asg', value)).to eq('id' => 'asg')
      end
    end

    it 'sends the new expiration timestamp in the body' do
      path = "#{base_url}/documents/doc/assignments/asg/reset-expiration"
      stub_request(:put, path).to_return(api_envelope({ 'id' => 'asg' }))

      resource = described_class.new(connection, 'acc')
      resource.reset_expiration('doc', 'asg', '2099-12-31T23:59:00Z')

      expect(
        a_request(:put, path).with(body: { 'expires_at' => '2099-12-31T23:59:00Z' })
      ).to have_been_made
    end

    it 'sends nil as an explicit JSON null rather than dropping the key' do
      path = "#{base_url}/documents/doc/assignments/asg/reset-expiration"
      stub_request(:put, path).to_return(api_envelope({ 'id' => 'asg' }))

      resource = described_class.new(connection, 'acc')
      resource.reset_expiration('doc', 'asg', nil)

      expect(a_request(:put, path).with(body: { 'expires_at' => nil })).to have_been_made
    end
  end

  describe '#whatsapp_notifications' do
    it 'gets the documented whatsapp-notifications endpoint' do
      path = "#{base_url}/documents/doc/assignments/asg/whatsapp-notifications"
      stub_request(:get, path).to_return(api_envelope([{ 'signer_id' => 'sig', 'sent_at' => '2026-07-07T12:00:00Z' }]))

      resource = described_class.new(connection, 'acc')
      result   = resource.whatsapp_notifications('doc', 'asg')

      expect(result.first['signer_id']).to eq('sig')
      expect(result.first['sent_at']).to eq('2026-07-07T12:00:00Z')
      expect(a_request(:get, path)).to have_been_made
    end

    it 'rejects a malformed non-Array success payload' do
      path = "#{base_url}/documents/doc/assignments/asg/whatsapp-notifications"
      stub_request(:get, path).to_return(api_envelope({ 'signer_id' => 'sig' }))

      resource = described_class.new(connection, 'acc')
      expect { resource.whatsapp_notifications('doc', 'asg') }
        .to raise_error(Assinafy::Error, /Array data payload/)
    end
  end

  it 'surfaces a required scroll without retrying or declaring it on the signer’s behalf' do
    resource = described_class.new(connection)
    request = stub_request(:post, "#{base_url}/documents/doc/assignments/asg")
              .with(query: { 'signer-access-code' => 'code' }, body: '[]')
              .to_return(json_response({ code: 'ScrollToEndRequired' }, status: 400))

    expect { resource.sign('doc', 'asg', [], signer_access_code: 'code') }
      .to raise_error(Assinafy::ApiError) { |error| expect(error.error_code).to eq('ScrollToEndRequired') }
    expect(request).to have_been_requested.once
  end

  it 'reads a scroll requirement and only declares it through an explicit signer query' do
    resource = described_class.new(connection)
    query = { 'signer-access-code' => 'code' }
    stub_request(:get, "#{base_url}/sign")
      .with(query: query.merge(expand: 'envelope,require_scroll_to_end')) { |req| without_workspace_auth?(req) }
      .to_return(api_envelope({ 'require_scroll_to_end' => true }))
    result = resource.signer_document(signer_access_code: 'code', expand: %w[envelope require_scroll_to_end])
    expect(result.fetch('require_scroll_to_end')).to be(true)

    stub_request(:post, "#{base_url}/documents/doc/assignments/asg")
      .with(query: query.merge(scrolled_to_end: 'true'), body: '[]') { |req| without_workspace_auth?(req) }
      .to_return(api_envelope({ 'id' => 'asg' }))
    expect(resource.sign('doc', 'asg', [], signer_access_code: 'code', scrolled_to_end: true)).to eq('id' => 'asg')
    expect { resource.sign('doc', 'asg', [], signer_access_code: 'code', scrolled_to_end: 'false') }
      .to raise_error(Assinafy::ValidationError)
  end

  describe '#estimate_cost' do
    it 'requires the input used to price the chosen method before sending' do
      resource = described_class.new(connection, 'acc')
      expect { resource.estimate_cost('doc-1', { method: 'collect' }) }
        .to raise_error(Assinafy::ValidationError, /signer/)
      expect { resource.estimate_cost('doc-1', { method: 'virtual' }) }
        .to raise_error(Assinafy::ValidationError, /signer/)
      expect(a_request(:post, "#{base_url}/documents/doc-1/assignments/estimate-cost")).not_to have_been_made
    end

    it 'accepts signer descriptors without ids and sends correct body' do
      stub_request(:post, "#{base_url}/documents/doc-1/assignments/estimate-cost")
        .to_return(api_envelope({ 'total_credits' => 0.45 }))

      resource = described_class.new(connection, 'acc')
      resource.estimate_cost('doc-1', { signers: [{ verification_method: 'Whatsapp' }] })

      expect(
        a_request(:post, "#{base_url}/documents/doc-1/assignments/estimate-cost")
          .with(body: { 'method' => 'virtual', 'signers' => [{ 'verification_method' => 'Whatsapp' }] })
      ).to have_been_made
    end

    it 'prices each inferred collect signer once, even with multiple fields' do
      field = { signer_id: 'a', field_id: 'signature',
                display_settings: { left: 0, top: 0, width: 20, height: 10, fontSize: 8 } }
      entries = [{ page_id: 'page', fields: [field, field.merge(field_id: 'initial'), field.merge(signer_id: 'b')] }]
      body = { method: 'collect', signers: [{}, {}], entries: entries }
      stub_request(:post, "#{base_url}/documents/doc/assignments/estimate-cost")
        .with(body: body.to_json).to_return(api_envelope({ 'total_credits' => 0 }))

      result = described_class.new(connection, 'acc').estimate_cost('doc', method: 'collect', entries: entries)
      expect(result['total_credits']).to eq(0)
    end

    it 'omits creation-only fields from the estimate body' do
      path = "#{base_url}/documents/doc-1/assignments/estimate-cost"
      request = stub_request(:post, path)
                .with(body: { method: 'virtual', signers: [{ id: 's', verification_method: 'Email',
                                                            step: 1, embedded: true }] })
                .to_return(api_envelope({ 'total_credits' => 0 }))

      resource = described_class.new(connection, 'acc')
      resource.estimate_cost('doc-1', signers: [{ id: 's', verification_method: 'Email', step: 1, embedded: true }],
                                      reminder: 'daily',
                                      message: 'Ignored', max_total_credits: 1)
      expect(request).to have_been_requested.once
    end

    it 'rejects pricing a DigitalCertificate signer on a collect assignment before sending' do
      resource = described_class.new(connection, 'acc')

      expect do
        resource.estimate_cost(
          'doc-1',
          method: 'collect', signers: [{ verification_method: 'DigitalCertificate' }], entries: [{}]
        )
      end.to raise_error(Assinafy::ValidationError) { |error|
        expect(error.errors).to include(
          code:   described_class::DIGITAL_CERTIFICATE_REQUIRES_VIRTUAL,
          method: 'collect'
        )
      }
      expect(a_request(:post, "#{base_url}/documents/doc-1/assignments/estimate-cost")).not_to have_been_made
    end
  end

  describe '#signer_document' do
    it 'calls GET /sign with signer-access-code' do
      stub_request(:get, "#{base_url}/sign")
        .with(query: hash_including('signer-access-code' => 'code')) do |request|
          without_workspace_auth?(request)
        end
        .to_return(api_envelope({ 'id' => 'doc-1' }))

      resource = described_class.new(connection, 'acc')
      result = resource.signer_document(signer_access_code: 'code')

      expect(result['id']).to eq('doc-1')
      expect(
        a_request(:get, "#{base_url}/sign").with(query: hash_including('signer-access-code' => 'code'))
      ).to have_been_made
    end

    it 'rejects nil and blank access codes before making a request' do
      resource = described_class.new(connection, 'acc')

      [nil, '', ' '].each do |code|
        expect { resource.signer_document(signer_access_code: code) }
          .to raise_error(Assinafy::ValidationError, /Signer access code/)
      end
      expect(a_request(:get, "#{base_url}/sign")).not_to have_been_made
    end

    it 'rejects a non-boolean terms flag before making a request' do
      resource = described_class.new(connection, 'acc')

      expect do
        resource.signer_document(signer_access_code: 'code', has_accepted_terms: 'true')
      end.to raise_error(Assinafy::ValidationError, /has_accepted_terms/)
      expect(a_request(:get, "#{base_url}/sign")).not_to have_been_made
    end
  end

  describe '#sign' do
    it 'maps snake_case item keys to the camelCase keys the API expects' do
      stub_request(:post, "#{base_url}/documents/doc/assignments/asg")
        .with(query: hash_including('signer-access-code' => 'code')) do |request|
          without_workspace_auth?(request)
        end
        .to_return(api_envelope([]))

      resource = described_class.new(connection, 'acc')
      resource.sign(
        'doc',
        'asg',
        [{ item_id: 'i1', field_id: 'f1', page_id: 'p1', value: 'v1' }],
        signer_access_code: 'code'
      )

      expect(
        a_request(:post, "#{base_url}/documents/doc/assignments/asg")
          .with(
            query: hash_including('signer-access-code' => 'code'),
            body:  [{ 'itemId' => 'i1', 'fieldId' => 'f1', 'pageId' => 'p1', 'value' => 'v1' }]
          )
      ).to have_been_made
    end

    it 'passes through already-camelCase item keys unchanged' do
      stub_request(:post, "#{base_url}/documents/doc/assignments/asg")
        .with(query: hash_including('signer-access-code' => 'code')) do |request|
          without_workspace_auth?(request)
        end
        .to_return(api_envelope([]))

      resource = described_class.new(connection, 'acc')
      resource.sign(
        'doc',
        'asg',
        [{ 'itemId' => 'i1', 'fieldId' => 'f1', 'pageId' => 'p1', 'value' => 'v1' }],
        signer_access_code: 'code'
      )

      expect(
        a_request(:post, "#{base_url}/documents/doc/assignments/asg")
          .with(
            query: hash_including('signer-access-code' => 'code'),
            body:  [{ 'itemId' => 'i1', 'fieldId' => 'f1', 'pageId' => 'p1', 'value' => 'v1' }]
          )
      ).to have_been_made
    end

    it 'signs virtual assignments with an empty array and signer-only authentication' do
      resource = described_class.new(connection, 'acc')
      stub_request(:post, "#{base_url}/documents/doc/assignments/asg")
        .with(query: { 'signer-access-code' => 'code' }, body: '[]') do |request|
          !request.headers.key?('X-Api-Key') && !request.headers.key?('Authorization')
        end.to_return(api_envelope({ id: 'asg' }))
      expect(resource.sign('doc', 'asg', [], signer_access_code: 'code')).to eq('id' => 'asg')
      [nil, {}, ''].each do |items|
        expect { resource.sign('doc', 'asg', items, signer_access_code: 'code') }
          .to raise_error(Assinafy::ValidationError)
      end
    end

    it 'rejects non-Hash items and blank access codes without making a request' do
      resource = described_class.new(connection, 'acc')

      expect { resource.sign('doc', 'asg', ['bad'], signer_access_code: 'code') }
        .to raise_error(Assinafy::ValidationError, /Assignment item/)
      expect do
        resource.sign(
          'doc', 'asg',
          [{ item_id: 'item', field_id: 'field', page_id: 'page', value: 'Signed' }],
          signer_access_code: ' '
        )
      end.to raise_error(Assinafy::ValidationError, /Signer access code/)
      expect(a_request(:post, "#{base_url}/documents/doc/assignments/asg")).not_to have_been_made
    end

    it 'preserves checkbox, number, choice, null and omitted values for collect signing' do
      resource = described_class.new(connection, 'acc')
      items = [true, false, 0, 1.5, 'Annual', nil].map.with_index do |value, index|
        { itemId: "item-#{index}", fieldId: "field-#{index}", pageId: 'page', value: value }
      end
      items << { itemId: 'optional', fieldId: 'optional', pageId: 'page' }
      stub_request(:post, "#{base_url}/documents/doc/assignments/asg")
        .with(query: { 'signer-access-code' => 'code' }, body: items.to_json) do |request|
          without_workspace_auth?(request)
        end.to_return(api_envelope({ id: 'asg' }))

      expect(resource.sign('doc', 'asg', items, signer_access_code: 'code')).to eq('id' => 'asg')
    end

    it 'rejects missing IDs, unsafe IDs and values outside the JSON scalar types' do
      resource = described_class.new(connection, 'acc')

      valid = { item_id: 'item', field_id: 'field', page_id: 'page' }
      invalid = [Float::NAN, Float::INFINITY, [], {}].map { |value| valid.merge(value: value) }
      (invalid + [valid.except(:item_id), valid.merge(item_id: '../bad')]).each do |item|
        expect { resource.sign('doc', 'asg', [item], signer_access_code: 'code') }
          .to raise_error(Assinafy::ValidationError)
      end
      expect(a_request(:post, "#{base_url}/documents/doc/assignments/asg")).not_to have_been_made
    end
  end

  describe '#decline' do
    it 'calls the documented reject endpoint' do
      stub_request(:put, "#{base_url}/documents/doc/assignments/asg/reject")
        .with(query: hash_including('signer-access-code' => 'code')) do |request|
          without_workspace_auth?(request)
        end
        .to_return(api_envelope([]))

      resource = described_class.new(connection, 'acc')
      resource.decline('doc', 'asg', decline_reason: 'No', signer_access_code: 'code')

      expect(
        a_request(:put, "#{base_url}/documents/doc/assignments/asg/reject")
          .with(query: hash_including('signer-access-code' => 'code'))
      ).to have_been_made
    end

    it 'rejects a nil access code without making a request' do
      resource = described_class.new(connection, 'acc')

      expect do
        resource.decline('doc', 'asg', decline_reason: 'No', signer_access_code: nil)
      end.to raise_error(Assinafy::ValidationError, /Signer access code/)
      expect(a_request(:put, "#{base_url}/documents/doc/assignments/asg/reject")).not_to have_been_made
    end

    it 'rejects a non-String or blank decline reason before making a request' do
      resource = described_class.new(connection, 'acc')

      [nil, ' ', 123].each do |reason|
        expect do
          resource.decline('doc', 'asg', decline_reason: reason, signer_access_code: 'code')
        end.to raise_error(Assinafy::ValidationError, /Decline reason/)
      end
      expect(a_request(:put, "#{base_url}/documents/doc/assignments/asg/reject")).not_to have_been_made
    end
  end

  describe 'biometric identity review' do
    let(:resource) { described_class.new(connection, 'acc') }
    let(:url) { "#{base_url}/documents/doc/assignments/asg/signers/signer/identity-verification" }
    let(:review) { { 'id' => 'verification', 'status' => 'InReview', 'images' => ['face'] } }

    it 'reads a review with workspace credentials' do
      stub_request(:get, url).with(headers: { 'X-Api-Key' => 'test-key' }).to_return(api_envelope(review))

      expect(resource.identity_review('doc', 'asg', 'signer')).to eq(review)
    end

    {
      'face'           => 'image/jpeg',
      'document_front' => 'image/png',
      'document_pdf'   => 'application/pdf'
    }.each do |name, mime|
      it "returns binary #{name} evidence with workspace credentials" do
        bytes = "\xFF\x00evidence".b
        stub_request(:get, "#{url}/images/#{name}")
          .with(headers: { 'X-Api-Key' => 'test-key' })
          .to_return(status: 200, body: bytes, headers: { 'Content-Type' => mime })

        expect(resource.identity_review_image('doc', 'asg', 'signer', name)).to eq(bytes)
      end
    end

    %w[Approved Rejected].each do |decision|
      it "sends the exact #{decision} review decision and note with workspace credentials" do
        status = decision == 'Approved' ? 'Approved' : 'Declined'
        decided = review.merge('status' => status, 'images' => [], 'review_note' => 'Checked')
        stub_request(:post, "#{url}/review")
          .with(headers: { 'X-Api-Key' => 'test-key' }, body: { 'decision' => decision, 'note' => 'Checked' })
          .to_return(api_envelope(decided))

        expect(resource.decide_identity_review('doc', 'asg', 'signer', decision: decision, note: 'Checked'))
          .to eq(decided)
      end
    end

    it 'omits a nil note and accepts an empty or 2000-character note' do
      [nil, '', 'x' * 2000].each do |note|
        body = { 'decision' => 'Approved', 'note' => note }.compact
        stub_request(:post, "#{url}/review").with(body: body).to_return(api_envelope(review))

        expect(resource.decide_identity_review('doc', 'asg', 'signer', decision: 'Approved', note: note)).to eq(review)
      end
    end

    it 'rejects invalid decisions, notes, image names and path segments before sending' do
      [nil, 'approved', 'Declined'].each do |decision|
        expect { resource.decide_identity_review('doc', 'asg', 'signer', decision: decision) }
          .to raise_error(Assinafy::ValidationError, /Decision/)
      end
      [false, 123, 'x' * 2001].each do |note|
        expect { resource.decide_identity_review('doc', 'asg', 'signer', decision: 'Approved', note: note) }
          .to raise_error(Assinafy::ValidationError, /note/)
      end
      [nil, '../face', 'selfie'].each do |name|
        expect { resource.identity_review_image('doc', 'asg', 'signer', name) }
          .to raise_error(Assinafy::ValidationError, /Image name/)
      end
      [['..', 'asg', 'signer'], ['doc', 'a/b', 'signer'], ['doc', 'asg', '']].each do |ids|
        expect { resource.identity_review(*ids) }.to raise_error(Assinafy::ValidationError)
        expect { resource.identity_review_image(*ids, 'face') }.to raise_error(Assinafy::ValidationError)
        expect { resource.decide_identity_review(*ids, decision: 'Approved') }.to raise_error(Assinafy::ValidationError)
      end
    end

    it 'propagates missing evidence and refuses text masquerading as an image' do
      stub_request(:get, "#{url}/images/face").to_return(json_response({ 'message' => 'Review closed' }, status: 404))
      expect { resource.identity_review_image('doc', 'asg', 'signer', 'face') }
        .to raise_error(Assinafy::ApiError) { |error| expect(error.status_code).to eq(404) }

      stub_request(:get, "#{url}/images/face").to_return(status: 200, body: '<html>Error</html>',
                                                         headers: { 'Content-Type' => 'text/html' })
      expect { resource.identity_review_image('doc', 'asg', 'signer', 'face') }
        .to raise_error(Assinafy::Error, /binary/)
    end
  end

  describe 'assignment preflight' do
    it 'rejects collect positions outside the numeric range used to stamp a field' do
      settings = { left: 0, top: 0, width: 20, height: 10, fontSize: 8 }
      [{ fontSize: 10**400 }, { left: Float::MAX, width: Float::MAX }, { top: Float::INFINITY }].each do |bad|
        field = { signer_id: 's', field_id: 'field', display_settings: settings.merge(bad) }
        expect { described_class.build_payload(method: 'collect', entries: [{ page_id: 'page', fields: [field] }]) }
          .to raise_error(Assinafy::ValidationError, /display_settings/)
      end
    end

    it 'rejects mismatched channels and malformed signer references' do
      [{ id: 'a', verification_method: 'Email', notification_methods: ['Whatsapp'] },
       { id: 'a', verification_method: false }, { id: 'a', notification_methods: false },
       { id: ' ' }].each do |signer|
        expect { described_class.build_payload(signers: [signer]) }.to raise_error(Assinafy::ValidationError)
      end
    end

    it 'rejects incomplete and non-contiguous step sequences' do
      [[{ id: 'a', step: 1 }, { id: 'b' }], [{ id: 'a', step: 2 }],
       [{ id: 'a', step: 1 }, { id: 'b', step: 10**10 }]].each do |signers|
        expect { described_class.build_payload(signers: signers) }.to raise_error(Assinafy::ValidationError)
      end
    end

    it 'requires a certificate signer to have its own step' do
      expect do
        described_class.build_payload(signers: [{ id: 'a', verification_method: 'DigitalCertificate' }, { id: 'b' }])
      end.to raise_error(Assinafy::ValidationError, /alone/)
      expect(described_class.build_payload(signers: [
                                             { id: 'a', verification_method: 'DigitalCertificate', step: 1 },
                                             { id: 'b', step: 2 }
                                           ])['signers'].length).to eq(2)
    end

    it 'rejects a malformed expiration on reset before sending a request' do
      resource = described_class.new(connection, 'acc')
      expect { resource.reset_expiration('doc', 'assignment', 'bad') }
        .to raise_error(Assinafy::ValidationError, /expires_at/)
    end
  end

  describe 'embedded signing and credit ceilings' do
    it 'preserves embedded false and zero credit ceilings in the request' do
      body = described_class.build_payload(signers: [{ id: 'signer', embedded: false }], max_total_credits: 0)
      expect(body).to include('max_total_credits' => 0, 'signers' => [{ 'id' => 'signer', 'embedded' => false }])
    end

    it 'treats a nil embedded flag as left out' do
      body = described_class.build_payload(signers: [{ id: 'signer', embedded: nil }])
      expect(body['signers']).to eq([{ 'id' => 'signer' }])
    end

    it 'rejects non-boolean embedded flags and unsupported embedded verification' do
      ['true', 1].each do |flag|
        expect { described_class.build_payload(signers: [{ id: 'signer', embedded: flag }]) }
          .to raise_error(Assinafy::ValidationError, /embedded/)
      end
      %w[DigitalCertificate IdDocumentFaceMatchBasic].each do |method|
        expect do
          described_class.build_payload(signers: [{ id: 'signer', embedded: true, verification_method: method }])
        end.to raise_error(Assinafy::ValidationError, /Embedded signing/)
      end
      expect { described_class.build_payload(signers: ['signer'], max_total_credits: -1) }
        .to raise_error(Assinafy::ValidationError, /max_total_credits/)
    end

    it 'creates an embed session with workspace authentication and no body' do
      path = "#{base_url}/documents/doc/assignments/asg/signers/signer/embed-sessions"
      result = { 'url' => 'https://app.assinafy.com.br/embed/token', 'expires_at' => '2099-01-01T00:00:00Z' }
      stub_request(:post, path).with(headers: { 'X-Api-Key' => 'test-key' }, body: nil).to_return(api_envelope(result))
      resource = described_class.new(connection)

      expect(resource.create_embed_session('doc', 'asg', 'signer')).to eq(result)
      expect { resource.create_embed_session('doc', '../asg', 'signer') }.to raise_error(Assinafy::ValidationError)
    end

    it 'exchanges the token once without workspace credentials and preserves the returned access code' do
      path = "#{base_url}/embed/sessions/#{'a' * 64}/exchange"
      stub_request(:post, path).with(body: { 'parent_origin' => 'https://app.example.com' }) do |request|
        without_workspace_auth?(request)
      end.to_return(api_envelope({ 'signer_access_code' => 'code', 'embed_origins' => ['https://app.example.com'] }))
      resource = described_class.new(connection)

      expect(resource.exchange_embed_session('a' * 64, parent_origin: 'https://app.example.com'))
        .to include('signer_access_code' => 'code')
      expect(a_request(:post, path)).to have_been_made.once
      expect { resource.exchange_embed_session('short') }.to raise_error(Assinafy::ValidationError)
      expect { resource.exchange_embed_session('a' * 64, parent_origin: "https://#{'a' * 248}") }
        .to raise_error(Assinafy::ValidationError)
    end

    it 'never retries a refused single-use exchange' do
      path = "#{base_url}/embed/sessions/#{'a' * 64}/exchange"
      stub_request(:post, path).to_return(api_envelope(nil, status: 409))

      expect { described_class.new(connection).exchange_embed_session('a' * 64) }.to raise_error(Assinafy::ApiError)
      expect(a_request(:post, path)).to have_been_made.once
    end

    it 'opens another envelope document with the requested expansion' do
      stub_request(:get, "#{base_url}/sign")
        .with(query: { 'signer-access-code' => 'code', 'expand' => 'envelope', 'document_id' => 'doc' })
        .to_return(api_envelope({ 'id' => 'doc', 'envelope' => { 'id' => 'env' } }))

      result = described_class.new(connection).signer_document(
        signer_access_code: 'code', expand: ['envelope'], document_id: 'doc'
      )
      expect(result['envelope']).to eq('id' => 'env')
    end
  end

  it 'preserves every published signing capacity and refuses unknown capacities' do
    described_class::SIGNER_CAPACITIES.each do |capacity|
      body = described_class.build_payload(signers: [{ id: 'signer', sign_as: capacity }])
      expect(body['signers'].first['sign_as']).to eq(capacity)
    end
    expect(described_class.build_payload(signers: [{ id: 'signer', sign_as: nil }])['signers'])
      .to eq([{ 'id' => 'signer' }])
    expect { described_class.build_payload(signers: [{ id: 'signer', sign_as: 'witness' }]) }
      .to raise_error(Assinafy::ValidationError)
  end

  it 'allows empty strings for image and optional collect item values' do
    resource = described_class.new(connection, 'acc')
    item = { itemId: 'item', fieldId: 'field', pageId: 'page', value: '' }
    stub_request(:post, "#{base_url}/documents/doc/assignments/asg")
      .with(query: { 'signer-access-code' => 'code' }, body: [item].to_json).to_return(api_envelope({ id: 'asg' }))
    expect(resource.sign('doc', 'asg', [item], signer_access_code: 'code')).to eq('id' => 'asg')
  end

  describe '#schedule' do
    let(:resource) { described_class.new(connection, 'acc') }
    let(:send_at) { (Time.now + 7200).to_i }

    it 'reuses assignment normalization and sends a Unix schedule with a zoned deadline' do
      body = { method: 'virtual', signers: [{ id: 'signer', sign_as: 'Witness' }], reminder: 'weekly', send_at: send_at,
               require_scroll_to_end: false, require_signature_image: true, allow_handoff: true,
               approvers: [{ id: 'reviewer' }],
               expires_at: Time.at(send_at + 7200).utc.iso8601, max_total_credits: 0 }
      stub_request(:post, "#{base_url}/documents/doc/scheduled-sends")
        .with(body: body, headers: { 'X-Api-Key' => 'test-key' }).to_return(api_envelope({ status: 'pending' }))
      payload = { signers: [{ signer_id: 'signer', sign_as: 'Witness' }], reminder: 'weekly',
                  require_scroll_to_end: false, require_signature_image: true, allow_handoff: true,
               approvers: [{ id: 'reviewer' }],
                  expires_at: send_at + 7200, max_total_credits: 0 }
      expect(resource.schedule('doc', payload, send_at: send_at)).to eq('status' => 'pending')
      expect(payload[:expires_at]).to eq(send_at + 7200)
    end

    it 'refuses malformed payloads and deadlines too close to delivery before the network' do
      expect { resource.schedule('doc', { signers: [] }, send_at: send_at) }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.schedule('../doc', { signers: ['s'] }, send_at: send_at) }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.schedule('doc', { signers: ['s'], expires_at: send_at + 7199 }, send_at: send_at) }
        .to raise_error(Assinafy::ValidationError)
    end
  end
end
