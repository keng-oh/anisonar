require 'rails_helper'

RSpec.describe "曲の Spotify 候補 API", type: :request do
  let(:client) { instance_double(Spotify::Client) }
  let(:artist) { create(:artist, name: "梶浦由記") }
  let(:song) { create(:song, title: "曲A", artist: artist) }

  before do
    sign_in create(:user, :admin)
    allow(Spotify::Client).to receive(:new).and_return(client)
  end

  def stub_track(*artists)
    allow(client).to receive(:search_track).and_return([ {
      "id" => "t1", "name" => "曲A",
      "artists" => artists.map { |id, name| { "id" => id, "name" => name } },
      "album" => { "id" => "al1", "name" => "アルバムA", "release_date" => "2024-01-01",
                   "images" => [ { "url" => "https://example.com/a.jpg" } ] }
    } ])
  end

  it "曲名とアーティスト名で検索し、候補を返す" do
    stub_track([ "other", "別の人" ], [ "yuki", "梶浦 由記" ])

    get spotify_candidates_api_admin_song_path(song)

    expect(client).to have_received(:search_track).with('track:"曲A" artist:"梶浦由記"', limit: 5)
    expect(response.parsed_body).to eq([ {
      "id" => "t1", "name" => "曲A", "artists" => "別の人, 梶浦 由記", "artist_spotify_id" => "yuki",
      "album_name" => "アルバムA", "album_platform_id" => "al1",
      "album_image_url" => "https://example.com/a.jpg", "album_release_date" => "2024-01-01",
      "url" => "https://open.spotify.com/track/t1"
    } ])
  end

  it "「A（x）・B（y）」と「A（x）、B（y）」を同じ名前とみなす" do
    artist.update!(name: "アクア（雨宮天）、めぐみん（高橋李依）")
    stub_track([ "pair", "アクア(雨宮天)・めぐみん(高橋李依)" ])

    get spotify_candidates_api_admin_song_path(song)

    expect(response.parsed_body.sole["artist_spotify_id"]).to eq("pair")
  end

  it "名前が一致しなければ、アーティストの Spotify ID を付けない" do
    stub_track([ "other", "別の人" ])

    get spotify_candidates_api_admin_song_path(song)

    expect(response.parsed_body.sole["artist_spotify_id"]).to be_nil
  end

  it "Spotify のエラーは 502 で返す" do
    allow(client).to receive(:search_track).and_raise(Spotify::Client::Error, "HTTP 429")

    get spotify_candidates_api_admin_song_path(song)

    expect(response).to have_http_status(:bad_gateway)
    expect(response.parsed_body).to eq("error" => "HTTP 429")
  end

  it "管理者以外には返さない" do
    sign_in create(:user)

    get spotify_candidates_api_admin_song_path(song)

    expect(response).to have_http_status(:forbidden)
  end
end
