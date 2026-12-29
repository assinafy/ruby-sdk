# frozen_string_literal: true

RSpec.describe 'Idempotent creation' do # rubocop:disable RSpec/DescribeClass
  let(:base_url) { 'https://api.assinafy.com.br/v1' }
  let(:client)   { Assinafy::Client.new(api_key: 'test-key', account_id: 'acc') }

  {
    accounts: ['accounts', { name: 'Example' }],
    teams:    ['accounts/acc/teams', { name: 'Example' }],
    signers:  ['accounts/acc/signers', { full_name: 'Example' }],
    fields:   ['accounts/acc/fields', { name: 'Example', type: 'text' }],
    tags:     ['accounts/acc/tags', { name: 'Example' }]
  }.each do |name, (path, body)|
    it "sends the #{name} key as a header, from keywords, a Hash or string keys" do
      resource = client.public_send(name)
      request = stub_request(:post, "#{base_url}/#{path}")
                .with(body: body, headers: { 'Idempotency-Key' => 'once' }).to_return(api_envelope({ id: 'new' }))

      expect(resource.create(**body, idempotency_key: 'once')).to eq('id' => 'new')
      expect(resource.create(body, idempotency_key: 'once')).to eq('id' => 'new')
      expect(resource.create(body.transform_keys(&:to_s).merge('idempotency_key' => 'once'))).to eq('id' => 'new')
      expect(request).to have_been_requested.times(3)
      expect(client.faraday_connection.headers).not_to have_key('Idempotency-Key')
    end

    it "creates #{name} without a key and refuses an unsafe one" do
      resource = client.public_send(name)
      request = stub_request(:post, "#{base_url}/#{path}").with(body: body) { |r| !r.headers.key?('Idempotency-Key') }
                                                          .to_return(api_envelope({ id: 'new' }))
      expect(resource.create(**body)).to eq('id' => 'new')
      ['', "a\nb", 1].each do |key|
        expect { resource.create(**body, idempotency_key: key) }.to raise_error(Assinafy::ValidationError)
      end
      expect { resource.create }.to raise_error(Assinafy::ValidationError)
      expect(request).to have_been_requested.once
    end
  end

  it 'refuses keywords beside a payload, so a mistyped override cannot reach the default workspace' do
    %i[account_id account_id_override].each do |key|
      expect { client.signers.create({ full_name: 'Example' }, key => 'other') }
        .to raise_error(Assinafy::ValidationError, /workspace override/)
    end
    request = stub_request(:post, "#{base_url}/accounts/other/tags")
              .with(headers: { 'Idempotency-Key' => 'once' }).to_return(api_envelope({ id: 'tag' }))
    client.tags.create({ name: 'Example' }, 'other', idempotency_key: 'once')
    expect(request).to have_been_requested.once
  end

  it 'never takes a Hash default as the key' do
    payload = Hash.new('default').merge(name: 'Example')
    request = stub_request(:post, "#{base_url}/accounts/acc/tags")
              .with { |r| !r.headers.key?('Idempotency-Key') }.to_return(api_envelope({ id: 'tag' }))
    client.tags.create(payload)
    expect(request).to have_been_requested.once
  end

  it 'keeps the symbol team when an upload source has both key styles' do
    source = { buffer: '%PDF-1.4', file_name: 'contract.pdf', team_id: 'legal', 'team_id' => nil }
    request = stub_request(:post, "#{base_url}/accounts/acc/documents")
              .with { |r| r.body.include?('legal') }.to_return(api_envelope({ id: 'doc' }))
    client.documents.upload(source)
    expect(request).to have_been_requested.once
  end

  it 'sends the documented empty values' do
    stub_request(:post, "#{base_url}/accounts/acc/teams")
      .with(body: { name: 'Legal', visibility: nil }).to_return(api_envelope({ id: 'team' }))
    stub_request(:put, "#{base_url}/accounts/acc")
      .with(body: { primary_color: nil }).to_return(api_envelope({ id: 'acc' }))
    stub_request(:put, "#{base_url}/accounts/acc/tags/tag")
      .with(body: { color: '' }).to_return(api_envelope({ id: 'tag' }))
    expect(client.teams.create(name: 'Legal', visibility: nil)).to eq('id' => 'team')
    expect(client.accounts.update({ primary_color: nil })).to eq('id' => 'acc')
    expect(client.tags.update('tag', { color: '' })).to eq('id' => 'tag')
  end

  it 'sends the upload key as a header from options or an inline source' do
    source = { buffer: '%PDF-1.4', file_name: 'contract.pdf' }
    request = stub_request(:post, "#{base_url}/accounts/acc/documents")
              .with(headers: { 'Idempotency-Key' => 'once' }) { |r| !r.body.include?('once') }
              .to_return(api_envelope({ id: 'doc' }))
    expect(client.documents.upload(source, idempotency_key: 'once')).to eq('id' => 'doc')
    expect(client.documents.upload(**source, idempotency_key: 'once')).to eq('id' => 'doc')
    expect(request).to have_been_requested.twice
  end
end
