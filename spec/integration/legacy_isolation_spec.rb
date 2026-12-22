# frozen_string_literal: true

class LegacyIsoGeneric < Drasil::Parser
  def parse
    [{ parser: 'generic' }, {}]
  end
end

class LegacyIsoSpecific < Drasil::Parser
  def parse
    [{ parser: 'specific' }, {}]
  end
end

class LegacyIsoUser < Drasil::Base
  uri 'users/(:id)'
  attributes :id, :name
end

class LegacyIsoWrapped < Drasil::Base
  include_root_in_json true
  attributes :id, :name
end

RSpec.describe 'Isolation between Drasil.configure and clients', type: :integration do
  def configure_legacy(include_root:)
    Drasil.configure do |config|
      config.base_url = 'https://legacy.example.com'
      config.include_root_in_json = include_root
      config.add_parser '/users', LegacyIsoGeneric
    end
  end

  describe 'global include_root_in_json' do
    it 'does not reach resources of a client created before Drasil.configure' do
      client = build_test_client
      client.register_resource(:users, LegacyIsoUser)

      configure_legacy(include_root: true)

      expect(client.users.new(name: 'a').to_params).to eq('name' => 'a')
    end

    it 'does not reach resources of a client created after Drasil.configure' do
      configure_legacy(include_root: true)

      client = build_test_client
      client.register_resource(:users, LegacyIsoUser)

      expect(client.users.new(name: 'a').to_params).to eq('name' => 'a')
    end

    it 'still applies to resources that are not bound to a client' do
      configure_legacy(include_root: true)

      expect(LegacyIsoUser.new(name: 'a').to_params).to eq('legacy_iso_user' => { 'name' => 'a' })
    end

    it "loses to a class's own include_root_in_json" do
      configure_legacy(include_root: false)

      expect(LegacyIsoWrapped.new(name: 'a').to_params).to eq('legacy_iso_wrapped' => { 'name' => 'a' })
    end

    it 'is gone after Config.reset!' do
      configure_legacy(include_root: true)
      Drasil::Config.reset!

      expect(LegacyIsoUser.new(name: 'a').to_params).to eq('name' => 'a')
    end
  end

  describe 'parser routing in Drasil::Config' do
    it 'picks the most specific pattern regardless of registration order, like a client does' do
      Drasil::Config.add_parser '/users', LegacyIsoGeneric
      Drasil::Config.add_parser '/users/:id/posts', LegacyIsoSpecific

      data, = Drasil::Config.parse('https://legacy.example.com/users/1/posts', {})

      expect(data).to eq(parser: 'specific')
    end

    it 'keeps registration order between equally specific patterns' do
      Drasil::Config.add_parser '/users/:id', LegacyIsoGeneric
      Drasil::Config.add_parser '/users/*', LegacyIsoSpecific

      data, = Drasil::Config.parse('https://legacy.example.com/users/1', {})

      expect(data).to eq(parser: 'generic')
    end
  end

  describe 'timeouts' do
    it 'applies Config.timeout and Config.open_timeout to the global connection' do
      Drasil.configure do |config|
        config.base_url = 'https://legacy.example.com'
        config.timeout = 12
        config.open_timeout = 3
        config.add_parser '/users', LegacyIsoGeneric
      end

      expect(Spyke::Base.connection.options.timeout).to eq(12)
      expect(Spyke::Base.connection.options.open_timeout).to eq(3)
    end
  end
end
