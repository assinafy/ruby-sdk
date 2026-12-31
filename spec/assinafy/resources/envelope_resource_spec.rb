# frozen_string_literal: true

RSpec.describe Assinafy::Resources::EnvelopeResource do
  let(:base_url) { 'https://api.assinafy.com.br/v1/accounts/acc/envelopes' }
  let(:resource) { described_class.new(build_test_connection, 'acc') }
  let(:envelope) { { 'id' => 'env', 'name' => 'Contract', 'message' => nil, 'documents' => [] } }
  let(:payload) do
    { name: 'Contract', signers: [{ id: 'signer' }], documents: [{ id: 'doc', signer_ids: ['signer'] }] }
  end

  it 'creates with a per-request idempotency header and preserves a zero credit ceiling' do
    request_payload = payload.merge(reminder: 'daily', max_total_credits: 0, allow_handoff: false,
                                    require_signature_image: true)
    request = stub_request(:post, base_url)
              .with(body:    request_payload.to_json,
                    headers: { 'X-Api-Key' => 'test-key', 'Idempotency-Key' => 'once' })
              .to_return(api_envelope(envelope))
    expect(resource.create(request_payload, idempotency_key: 'once')).to eq(envelope)
    expect(request).to have_been_requested.once
    expect(resource.instance_variable_get(:@connection).headers).not_to have_key('Idempotency-Key')
  end

  it 'estimates the same payload without creating an envelope' do
    cost = { 'total_credits' => 1.5, 'has_sufficient_resources' => true }
    with_reminder = payload.merge(reminder: 'weekly', allow_handoff: true, require_signature_image: false,
                                  signers: [{ id: 'signer', sign_as: 'Witness' }])
    stub_request(:post, "#{base_url}/estimate-cost").with(body: with_reminder.to_json).to_return(api_envelope(cost))
    expect(resource.estimate_cost(with_reminder)).to eq(cost)
  end

  it 'rejects non-boolean handoff and signature settings before sending an envelope' do
    expect { resource.create(payload.merge(require_signature_image: 'true')) }
      .to raise_error(Assinafy::ValidationError, /require_signature_image/)
    expect { resource.create(payload.merge(allow_handoff: 'false')) }
      .to raise_error(Assinafy::ValidationError, /allow_handoff/)
  end

  it 'hides signers on create, estimate and schedule, but not with a certificate signer' do
    hidden = payload.merge(hide_signers: true, hide_signer_count: true)
    stub_request(:post, base_url).with(body: hidden).to_return(api_envelope(envelope))
    stub_request(:post, "#{base_url}/estimate-cost").with(body: hidden).to_return(api_envelope({ total_credits: 0 }))
    stub_request(:post, base_url.sub('envelopes', 'scheduled-sends'))
      .with(body: hash_including('hide_signers' => true, 'hide_signer_count' => true))
      .to_return(api_envelope({ id: 'send' }))
    expect([resource.create(hidden), resource.estimate_cost(hidden)]).to eq([envelope, { 'total_credits' => 0 }])
    expect(resource.schedule(hidden, send_at: Time.now.to_i + 7200)).to eq('id' => 'send')

    certificate = [{ id: 'signer', verification_method: 'DigitalCertificate' }]
    [{ hide_signer_count: true }, { hide_signers: 1 }, { hide_signers: true, signers: certificate }].each do |bad|
      expect { resource.create(payload.merge(bad)) }.to raise_error(Assinafy::ValidationError, /hide_signer/)
    end
  end

  it 'lists paginated envelopes with the workspace override and filters' do
    stub_request(:get, base_url.sub('/acc/', '/override/'))
      .with(query: { status: 'open', 'per-page' => 10 })
      .to_return(json_response({ status: 200, data: [envelope] }, headers: { 'X-Pagination-Total-Count' => '3' }))
    expect(resource.list({ status: 'open', per_page: 10 }, 'override')).to eq(data: [envelope], meta: { total: 3 })
  end

  it 'gets an envelope and preserves explicit null when updating the message' do
    stub_request(:get, "#{base_url}/env").to_return(api_envelope(envelope))
    stub_request(:patch, "#{base_url}/env").with(body: '{"message":null}').to_return(api_envelope(envelope))
    expect(resource.get('env')).to eq(envelope)
    expect(resource.update('env', message: nil)).to eq(envelope)
  end

  it 'returns cancellation results and deletes an envelope without deleting its documents' do
    result = [{ 'id' => 'doc', 'status' => 'rejected_by_user', 'cancelled' => true }]
    stub_request(:put, "#{base_url}/env/cancel").to_return(api_envelope(result))
    stub_request(:delete, "#{base_url}/env").to_return(api_envelope([]))
    expect(resource.cancel('env')).to eq(result)
    expect(resource.delete('env')).to be_nil
  end

  it 'exposes a closed-document refusal without hiding its code' do
    stub_request(:delete, "#{base_url}/env/documents/doc")
      .to_return(json_response({ status: 409, message: 'Document is closed', code: 'DocumentClosed' }, status: 409))
    expect { resource.remove_document('env', 'doc') }.to raise_error(Assinafy::ApiError) do |error|
      expect(error.error_code).to eq('DocumentClosed')
    end
  end

  it 'adds and removes a document and resends an envelope invitation' do
    document = { id: 'doc', signer_ids: ['signer'] }
    stub_request(:post, "#{base_url}/env/documents").with(body: document.to_json).to_return(api_envelope(envelope))
    stub_request(:delete, "#{base_url}/env/documents/doc").to_return(api_envelope(envelope))
    stub_request(:put, "#{base_url}/env/signers/signer/resend").to_return(api_envelope({ is_sent: true }))
    expect(resource.add_document('env', document)).to eq(envelope)
    expect(resource.remove_document('env', 'doc')).to eq(envelope)
    expect(resource.resend_notification('env', 'signer')).to eq('is_sent' => true)
  end

  it 'reads paginated activities and binary archive bytes' do
    stub_request(:get, "#{base_url}/env/activities").with(query: { sort: 'id', page: 2 })
                                                    .to_return(api_envelope([{ document_id: 'doc' }]))
    stub_request(:get, "#{base_url}/env/download/original")
      .to_return(status: 200, body: "PK\x00\xFF".b, headers: { 'Content-Type' => 'application/zip' })
    expect(resource.activities('env', sort: 'id', page: 2)).to eq(data: [{ 'document_id' => 'doc' }])
    expect(resource.download('env', 'original')).to eq("PK\x00\xFF".b)
  end

  it 'rejects invalid IDs, filters, patches and header values before the network' do
    aggregate_failures do
      expect { resource.get('../escape') }.to raise_error(Assinafy::ValidationError)
      expect { resource.list(status: 'bad') }.to raise_error(Assinafy::ValidationError)
      expect { resource.list(search: false) }.to raise_error(Assinafy::ValidationError)
      expect { resource.update('env', {}) }.to raise_error(Assinafy::ValidationError)
      [false, 'x' * 65_536, 'é' * 32_768].each do |message|
        expect { resource.update('env', message: message) }.to raise_error(Assinafy::ValidationError)
      end
      expect { resource.update('env', document_ids: %w[doc doc]) }.to raise_error(Assinafy::ValidationError)
      expect { resource.create(payload, idempotency_key: "key\r\nInjected: value") }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.download('env', '../original') }.to raise_error(Assinafy::ValidationError)
    end
  end

  it 'rejects invalid creation shapes before any charge' do
    [{ name: '' }, { name: '<bad>' }, { message: false }, { signers: [] }, { documents: [] },
     { signers: [{ id: 'signer', step: 1 }] }, { max_total_credits: -1 }, { reminder: 'monthly' },
     { documents: [{ id: 'doc', signer_ids: ['other'] }] }].each do |invalid|
      expect { resource.create(payload.merge(invalid)) }.to raise_error(Assinafy::ValidationError)
    end
  end

  it 'accepts a document credit ceiling only when adding to an existing envelope' do
    document = { id: 'doc', signer_ids: ['signer'], max_total_credits: 0 }
    expect { resource.create(payload.merge(documents: [document])) }.to raise_error(Assinafy::ValidationError)
    stub_request(:post, "#{base_url}/env/documents").with(body: document.to_json).to_return(api_envelope(envelope))
    expect(resource.add_document('env', document)).to eq(envelope)
  end

  it 'rejects duplicate or unused signers and duplicate or oversized document lists' do
    aggregate_failures do
      expect { resource.create(payload.merge(signers: [{ id: 'signer' }, { id: 'unused' }])) }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.create(payload.merge(signers: [{ id: 'signer' }, { id: 'signer' }])) }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.create(payload.merge(documents: payload[:documents] * 2)) }
        .to raise_error(Assinafy::ValidationError)
      expect { resource.create(payload.merge(documents: payload[:documents] * 21)) }
        .to raise_error(Assinafy::ValidationError)
    end
  end

  it 'counts virtual and positioned fields and copy recipients across documents' do
    settings = { left: 0, top: 0, width: 1, height: 1, fontSize: 8 }
    field = { signer_id: 'signer', field_id: 'f', display_settings: settings }
    first = payload[:documents].first
    second = first.merge(id: 'annex', method: 'collect', entries: [{ page_id: 'page', fields: [field] * 2000 }])
    expect { resource.estimate_cost(payload.merge(documents: [first, second])) }
      .to raise_error(Assinafy::ValidationError, /fields/)

    first[:copy_receiver_ids] = Array.new(100) { |i| "c#{i}" }
    second = first.merge(id: 'annex', copy_receiver_ids: ['other'])
    expect { resource.create(payload.merge(documents: [first, second])) }
      .to raise_error(Assinafy::ValidationError, /copy receivers/)
  end

  it 'allows certificate signers on separate virtual documents but rejects sharing a document' do
    signers = [{ id: 'certificate', verification_method: 'DigitalCertificate' }, { id: 'signer' }]
    documents = [{ id: 'certificate-doc', signer_ids: ['certificate'] }, { id: 'doc', signer_ids: ['signer'] }]
    body = payload.merge(signers: signers, documents: documents)
    stub_request(:post, base_url).with(body: body.to_json).to_return(api_envelope(envelope))
    expect(resource.create(body)).to eq(envelope)
    documents[0][:signer_ids] << 'signer'
    expect { resource.create(body) }.to raise_error(Assinafy::ValidationError, /alone/)
  end

  it 'validates positioned collect fields against the document signer list' do
    settings = { left: 10, top: 10, width: 100, height: 40, fontSize: 12 }
    document = { id: 'doc', method: 'collect', signer_ids: ['signer'],
                 entries: [{ page_id: 'page', fields: [{ signer_id: 'other', field_id: 'field',
                                                       display_settings: settings }] }] }
    expect { resource.add_document('env', document) }.to raise_error(Assinafy::ValidationError)
    document[:entries][0][:fields][0][:signer_id] = 'signer'
    stub_request(:post, "#{base_url}/env/documents").with(body: document.to_json).to_return(api_envelope(envelope))
    expect(resource.add_document('env', document)).to eq(envelope)
  end

  it 'supports fractional and numeric text Unix deadlines on envelope documents' do
    [4_000_000_000.5, '4000000000'].each do |deadline|
      payload[:documents].first[:expires_at] = deadline
      stub_request(:post, base_url).with(body: payload.to_json).to_return(api_envelope(envelope))
      expect(resource.create(payload)).to eq(envelope)
    end
  end

  it 'estimates the whole envelope reminder without sending one' do
    cost = { 'total' => 0, 'has_sufficient_credits' => true }
    request = stub_request(:post, "#{base_url}/env/signers/signer/estimate-resend-cost")
              .with(headers: { 'X-Api-Key' => 'test-key' }).to_return(api_envelope(cost))
    expect(resource.estimate_resend_cost('env', 'signer')).to eq(cost)
    expect(request).to have_been_requested.once
    expect { resource.estimate_resend_cost('env', '../signer') }.to raise_error(Assinafy::ValidationError)
  end

  it 'schedules the same envelope payload without an idempotency header' do
    time = (Time.now + 7200).utc.iso8601
    payload[:reminder] = 'daily'
    payload[:allow_handoff] = false
    payload[:require_signature_image] = true
    request = stub_request(:post, base_url.sub('/envelopes', '/scheduled-sends'))
              .with(body: payload.merge(send_at: time).to_json) do |req|
                !req.headers.key?('Idempotency-Key') && req.headers['X-Api-Key'] == 'test-key'
              end.to_return(api_envelope({ status: 'pending' }))
    expect(resource.schedule(payload, send_at: time)).to eq('status' => 'pending')
    expect(request).to have_been_requested.once
  end

  it 'checks every scheduled document deadline and leaves the input unchanged' do
    time = (Time.now + 7200).to_i
    payload[:documents][0][:expires_at] = time + 7200
    original = Marshal.load(Marshal.dump(payload))
    body = Marshal.load(Marshal.dump(payload))
    body[:documents][0][:expires_at] = Time.at(time + 7200).utc.iso8601
    stub_request(:post, base_url.sub('/envelopes', '/scheduled-sends'))
      .with(body: body.merge(send_at: time).to_json).to_return(api_envelope({ status: 'pending' }))
    resource.schedule(payload, send_at: time)
    expect(payload).to eq(original)
    payload[:documents][0][:expires_at] = time + 7199
    expect { resource.schedule(payload, send_at: time) }.to raise_error(Assinafy::ValidationError)
  end

  describe '#set_team' do
    it 'files the entire envelope and rejects an empty team' do
      result = envelope.merge('team_id' => 'legal')
      stub_request(:put, "#{base_url}/env/team").with(body: { team_id: 'legal' }).to_return(api_envelope(result))

      expect(resource.set_team('env', 'legal')).to eq(result)
      expect { resource.set_team('env', '') }.to raise_error(Assinafy::ValidationError)
    end
  end
end
