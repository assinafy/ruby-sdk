# frozen_string_literal: true

RSpec.describe Assinafy::Resources::TeamResource do
  let(:teams) { Assinafy::Client.new(token: 'token', account_id: 'acc').teams }
  let(:url) { 'https://api.assinafy.com.br/v1/accounts/acc/teams' }
  let(:team) { { 'id' => 'legal', 'name' => 'Legal', 'visibility' => 'team', 'member_ids' => [] } }

  it 'lists teams as an array with the workspace token' do
    stub_request(:get, url).with(headers: { 'Authorization' => 'Bearer token' }).to_return(api_envelope([team]))
    expect(teams.list).to eq([team])
  end

  it 'creates a team and updates only the visibility' do
    stub_request(:post, url).with(body: { name: 'Legal' }).to_return(api_envelope(team))
    changed = team.merge('visibility' => 'sender')
    stub_request(:put, "#{url}/legal").with(body: { visibility: 'sender' }).to_return(api_envelope(changed))

    expect(teams.create(name: 'Legal')).to eq(team)
    expect(teams.update('legal', visibility: 'sender')).to eq(changed)
  end

  it 'adds members with reach information and returns the team on removal' do
    added = { 'team' => team.merge('member_ids' => ['user']), 'credentials' => [] }
    stub_request(:post, "#{url}/legal/members").with(body: { user_ids: ['user'] }).to_return(api_envelope(added))
    stub_request(:delete, "#{url}/legal/members/user").to_return(api_envelope(team))

    expect(teams.add_members('legal', ['user'])).to eq(added)
    expect(teams.remove_member('legal', 'user')).to eq(team)
  end

  it 'moves all contents with an explicit null or destination ID' do
    counts = { 'documents' => 2, 'envelopes' => 1, 'templates' => 3 }
    [nil, 'other'].each do |destination|
      stub_request(:put, "#{url}/legal/move").with(body: { team_id: destination }).to_return(api_envelope(counts))
      expect(teams.move('legal', destination)).to eq(counts)
    end
  end

  it 'refuses a nonempty team by default and preserves an explicitly empty destination query' do
    stub_request(:delete, "#{url}/legal").to_return(json_response({}, status: 409))
    expect { teams.delete('legal') }.to raise_error(Assinafy::ApiError) { |error| expect(error.status_code).to eq(409) }

    ['', 'other'].each do |destination|
      stub_request(:delete, "#{url}/legal").with(query: { team_id: destination })
                                           .to_return(api_envelope({ 'deleted' => true }))
      expect(teams.delete('legal', move_to: destination)).to eq('deleted' => true)
    end
  end

  it 'rejects invalid names and visibility before sending' do
    expect { teams.create(visibility: 'team') }.to raise_error(Assinafy::ValidationError)
    expect { teams.create(name: 'a' * 65) }.to raise_error(Assinafy::ValidationError)
    expect { teams.update('t', visibility: 'public') }.to raise_error(Assinafy::ValidationError)
    expect { teams.update('t', {}) }.to raise_error(Assinafy::ValidationError)
    expect { teams.update('t', extra: true) }.to raise_error(Assinafy::ValidationError)
  end

  it 'rejects invalid IDs and destinations before sending' do
    expect { teams.add_members('t', []) }.to raise_error(Assinafy::ValidationError)
    expect { teams.add_members('t', [' ']) }.to raise_error(Assinafy::ValidationError)
    expect { teams.remove_member('t', '..') }.to raise_error(Assinafy::ValidationError)
    expect { teams.delete('../other') }.to raise_error(Assinafy::ValidationError)
    expect { teams.delete('t', move_to: false) }.to raise_error(Assinafy::ValidationError)
    expect { teams.move('t', '') }.to raise_error(Assinafy::ValidationError)
    expect { teams.list('/') }.to raise_error(Assinafy::ValidationError)
  end
end
