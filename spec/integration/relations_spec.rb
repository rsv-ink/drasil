# frozen_string_literal: true

RSpec.describe 'Relations' do
  describe 'refining a relation that was already loaded' do
    it 'makes a new request instead of reusing the loaded result' do
      stub_request(:get, api('/users')).to_return(json(data: [{ id: 1 }, { id: 2 }]))
      filtered = stub_request(:get, api('/users?role=admin')).to_return(json(data: [{ id: 2 }]))

      all = TestApi::User.all
      expect(all.to_a.size).to eq(2)

      expect(all.where(role: 'admin').to_a.map(&:id)).to eq([2])
      expect(filtered).to have_been_requested
      expect(all.to_a.size).to eq(2)
    end

    it 'does the same for page' do
      stub_request(:get, api('/users?page=1')).to_return(json(data: [{ id: 1 }]))
      second = stub_request(:get, api('/users?page=2')).to_return(json(data: [{ id: 2 }]))

      first = TestApi::User.page(1)
      first.to_a

      expect(first.page(2).to_a.map(&:id)).to eq([2])
      expect(second).to have_been_requested
    end
  end

  describe 'association uri override' do
    before { stub_request(:get, %r{users/\d+/(posts|drafts)}).to_return(json(data: [])) }

    it 'applies to that relation only' do
      TestApi::User.new(id: 1).posts.with('users/:user_id/drafts').to_a
      TestApi::User.new(id: 2).posts.to_a

      expect(a_request(:get, api('/users/1/drafts'))).to have_been_made
      expect(a_request(:get, api('/users/2/posts'))).to have_been_made
    end

    it 'appends a symbol once, however many times it is called' do
      2.times { TestApi::User.new(id: 1).posts.with(:recent).to_a }

      # `//`: o `(:id)` vazio do padrão, como no Spyke.
      expect(a_request(:get, api('/users/1/posts//recent'))).to have_been_made.twice
    end
  end

  describe 'next_page?' do
    it 'treats non numeric metadata as zero instead of raising' do
      stub_request(:get, api('/users')).to_return(json(data: [], total_pages: { a: 1 }, page: [2]))

      expect(TestApi::User.all.next_page?).to be(false)
    end
  end
end
