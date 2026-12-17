# frozen_string_literal: true

RSpec.describe Assinafy::Configuration do
  it 'normalizes settings on reassignment and preserves the previous values after invalid input' do
    config = described_class.new
    config.base_url = 'https://example.com/v1/'
    config.timeout = '45'
    expect { config.base_url = 'relative' }.to raise_error(Assinafy::ValidationError)
    expect { config.timeout = 0 }.to raise_error(Assinafy::ValidationError)
    expect(config.base_url).to eq('https://example.com/v1')
    expect(config.timeout).to eq(45)
  end
end
