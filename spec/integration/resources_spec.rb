# frozen_string_literal: true

RSpec.describe 'Resources bound to a client' do
  describe 'reading' do
    it 'finds a record through the client connection, with its headers' do
      request = stub_request(:get, api('/users/1'))
                .with(headers: { 'Authorization' => 'Bearer client-token' })
                .to_return(json(data: { id: 1, name: 'Ana' }))

      user = TestApi::User.find(1)

      expect(user).to be_a(TestApi::User)
      expect(user.name).to eq('Ana')
      expect(request).to have_been_requested
    end

    it 'sends where() conditions and scopes as query params' do
      request = stub_request(:get, api('/users?active=true&role=admin')).to_return(json(data: [{ id: 1 }]))

      expect(TestApi::User.active.where(role: 'admin').to_a.size).to eq(1)
      expect(request).to have_been_requested
    end

    it 'raises RecordNotFound, which is a Spyke::ResourceNotFound, for a blank id' do
      expect { TestApi::User.find(nil) }
        .to raise_error(Drasil::RecordNotFound, "Couldn't find TestApi::User without an id")
      expect(Drasil::RecordNotFound.ancestors).to include(Spyke::ResourceNotFound, Drasil::Failure)
    end

    it 'raises RecordNotFound when the API answers successfully with no data' do
      stub_request(:get, api('/users/7')).to_return(status: 204, body: '')

      expect { TestApi::User.find(7) }.to raise_error(Drasil::RecordNotFound, /id=7/)
    end
  end

  describe 'writing' do
    it 'creates without a root key by default, as v1.x did' do
      request = stub_request(:post, api('/users'))
                .with(body: { name: 'Ana' }.to_json)
                .to_return(json({ data: { id: 9, name: 'Ana' } }, status: 201))

      user = TestApi::User.create(name: 'Ana')

      expect(user.id).to eq(9)
      expect(request).to have_been_requested
    end

    it 'updates with PUT and the changed attributes' do
      stub_request(:get, api('/users/1')).to_return(json(data: { id: 1, name: 'Ana' }))
      request = stub_request(:put, api('/users/1'))
                .with(body: hash_including('name' => 'Bia'))
                .to_return(json(data: { id: 1, name: 'Bia' }))

      user = TestApi::User.find(1)
      user.name = 'Bia'
      user.save

      expect(request).to have_been_requested
    end

    it 'destroys with DELETE and accepts an empty answer' do
      request = stub_request(:delete, api('/users/1')).to_return(status: 204, body: '')

      TestApi::User.new(id: 1).destroy

      expect(request).to have_been_requested
    end

    it 'wraps the body when the class declares include_root_in_json' do
      request = stub_request(:post, api('/accounts'))
                .with(body: { account: { name: 'Loja' } }.to_json)
                .to_return(json(data: { id: 1 }))

      TestApi::Account.create(name: 'Loja')

      expect(request).to have_been_requested
    end
  end

  describe 'associations' do
    it 'loads has_many through the nested uri, on the same client' do
      request = stub_request(:get, api('/users/1/posts')).to_return(json(data: [{ id: 5, title: 'Oi' }]))

      posts = TestApi::User.new(id: 1).posts.to_a

      expect(posts.map(&:class)).to eq([TestApi::Post])
      expect(posts.first.title).to eq('Oi')
      expect(request).to have_been_requested
    end

    it 'builds embedded associations without another request' do
      stub_request(:get, api('/users/1'))
        .to_return(json(data: { id: 1, posts: [{ id: 5 }], profile: { id: 2, title: 'Perfil' } }))

      user = TestApi::User.find(1)

      expect(user.posts.map(&:id)).to eq([5])
      expect(user.profile.title).to eq('Perfil')
    end
  end

  describe 'custom actions' do
    it 'returns a Drasil::Result carrying status and headers' do
      stub_request(:post, api('/users/1/suspend'))
        .to_return(status: 202, body: { message: 'queued' }.to_json, headers: { 'X-Request-Id' => 'abc' })

      result = TestApi::User.request(:post, 'users/1/suspend')

      expect(result).to be_a(Drasil::Result)
      expect(result.status).to eq(202)
      expect(result.headers['x-request-id']).to eq('abc')
      expect(result.data[:message]).to eq('queued')
    end

    it 'handles an empty body without a parsing error' do
      stub_request(:post, api('/users/1/suspend')).to_return(status: 204, body: '')

      result = TestApi::User.request(:post, 'users/1/suspend')

      expect(result.status).to eq(204)
      expect(result.data).to be_nil
    end
  end
end
