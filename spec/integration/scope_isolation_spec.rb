# frozen_string_literal: true

class ScopeIsoParser < Drasil::Parser
  def parse
    [@response, {}]
  end
end

class ScopeIsoPost < Drasil::Base
  uri 'posts/(:id)'
end

class ScopeIsoUser < Drasil::Base
  uri 'users/(:id)'

  # A class method reached through a relation that queries another resource
  def self.posts_of_admins(posts)
    where(role: 'admin').map { |user| posts.where(author: user.id).to_a }
  end
end

# Spyke keeps the current scope per class *name*. Classes scoped to a client are
# anonymous, so without Drasil's override they all share one slot.
RSpec.describe 'Scope isolation between client-scoped resources', type: :integration do
  def build(base_url)
    client = Drasil::Client.new(base_url: base_url) { |config| config.add_parser('/**', ScopeIsoParser) }
    client.register_resource(:users, ScopeIsoUser)
    client.register_resource(:posts, ScopeIsoPost)
    client
  end

  let(:client_a) { build('https://a.example.com') }
  let(:client_b) { build('https://b.example.com') }

  before do
    stub_request(:get, %r{a\.example\.com/users}).to_return(status: 200, body: '[{"id":1}]')
    stub_request(:get, %r{example\.com/posts}).to_return(status: 200, body: '[]')
  end

  it 'queries the other resource of the same client, not the scope in progress' do
    client_a.users.where(active: true).posts_of_admins(client_a.posts)

    expect(WebMock).to have_requested(:get, 'https://a.example.com/posts').with(query: { author: '1' })
    expect(WebMock).not_to have_requested(:get, 'https://a.example.com/users').with(query: hash_including(author: '1'))
  end

  it 'queries the resource of another client on that client' do
    client_a.users.where(active: true).posts_of_admins(client_b.posts)

    expect(WebMock).to have_requested(:get, 'https://b.example.com/posts').with(query: { author: '1' })
  end

  it 'leaves no scope behind once the query finishes' do
    client_a.users.where(active: true).posts_of_admins(client_a.posts)

    expect(Thread.current[:drasil_current_scopes]).to be_empty
  end
end
