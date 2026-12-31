require 'rails_helper'
require 'webmock/rspec'

RSpec.describe Spotify::Client do
  let(:client) { described_class.new(client_id: "id", client_secret: "secret") }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:search_url) { %r{\Ahttps://api\.spotify\.com/v1/search} }

  before do
    allow(Rails).to receive(:cache).and_return(cache)
    stub_request(:post, described_class::TOKEN_URL).to_return(status: 200, body: { access_token: "token" }.to_json, headers: { "Content-Type" => "application/json" })
  end

  it "検索結果のトラックを返す" do
    stub_request(:get, search_url).to_return(status: 200, body: { tracks: { items: [ { "id" => "t1" } ] } }.to_json, headers: { "Content-Type" => "application/json" })

    expect(client.search_track("曲")).to eq [ { "id" => "t1" } ]
  end

  describe "アルバムの取得" do
    let(:album_url) { "https://api.spotify.com/v1/albums/al1" }
    let(:tracks_url) { "#{album_url}/tracks" }
    let(:json) { { "Content-Type" => "application/json" } }

    it "get_album は market=JP で取得し、応答の本文をそのまま返す" do
      body = {
        "id" => "al1", "name" => "サウンドトラック", "images" => [ { "url" => "https://example.com/a.jpg" } ], "release_date" => "2024-01-01",
        "tracks" => { "items" => [ { "id" => "t1", "name" => "曲", "artists" => [ { "id" => "a1", "name" => "歌手" } ] } ], "next" => nil }
      }
      request = stub_request(:get, album_url)
        .with(query: { "market" => "JP" }, headers: { "Authorization" => "Bearer token" })
        .to_return(status: 200, body: body.to_json, headers: json)

      expect(client.get_album("al1")).to eq body
      expect(request).to have_been_requested.once
    end

    it "album_tracks は market=JP・limit=50 と指定の offset で取得し、items と next を返す" do
      body = { "items" => [ { "id" => "t51" } ], "next" => "#{tracks_url}?offset=100&limit=50" }
      request = stub_request(:get, tracks_url)
        .with(query: { "market" => "JP", "limit" => "50", "offset" => "50" }, headers: { "Authorization" => "Bearer token" })
        .to_return(status: 200, body: body.to_json, headers: json)

      expect(client.album_tracks("al1", offset: 50)).to eq body
      expect(request).to have_been_requested.once
    end

    it "get_album が失敗の応答なら Error にする" do
      stub_request(:get, album_url).with(query: hash_including({})).to_return(status: 404, body: { error: "not found" }.to_json, headers: json)

      expect { client.get_album("al1") }.to raise_error(described_class::Error, /404/)
    end

    it "album_tracks が失敗の応答なら Error にする" do
      stub_request(:get, tracks_url).with(query: hash_including({})).to_return(status: 503)

      expect { client.album_tracks("al1", offset: 50) }.to raise_error(described_class::Error, /503/)
    end
  end

  context "429（レート制限）が返った場合" do
    # Retry-After を待つと Sidekiq のスレッドが止まり、楽曲の取り込みが進まなくなった（本番で発生）
    it "Retry-After が長ければ待たずに Error にし、解けるまでの時刻を記録する" do
      stub_request(:get, search_url).to_return(status: 429, headers: { "Retry-After" => "3600" })

      started = Time.current
      expect { client.search_track("曲") }.to raise_error(described_class::Error, /429/)
      expect(Time.current - started).to be < 5
      expect(described_class.rate_limited_until).to be_within(5.seconds).of(1.hour.from_now)
    end

    it "制限中は API を呼ばずに Error にする" do
      stub_request(:get, search_url).to_return(status: 429, headers: { "Retry-After" => "3600" })
      expect { client.search_track("曲") }.to raise_error(described_class::Error)

      expect { client.get_track("t1") }.to raise_error(described_class::Error, /レート制限中/)
      expect(a_request(:get, %r{/v1/tracks/})).not_to have_been_made
    end

    it "Retry-After が短ければ待ってやり直す" do
      stub_request(:get, search_url)
        .to_return({ status: 429, headers: { "Retry-After" => "0" } },
                   { status: 200, body: { tracks: { items: [] } }.to_json, headers: { "Content-Type" => "application/json" } })

      expect(client.search_track("曲")).to eq []
      expect(described_class.rate_limited_until).to be_nil
    end
  end
end
