require 'rails_helper'

RSpec.describe "曲の Spotify 手動連携", type: :request do
  let(:artist) { create(:artist) }
  let(:song) { create(:song, artist: artist) }
  let(:album_params) do
    { album_platform_id: "al1", album_name: "アルバムA", album_image_url: "https://example.com/a.jpg", album_release_date: "2024-01-01" }
  end

  before { sign_in create(:user, :admin) }

  def link_song(**params)
    post spotify_link_admin_song_path(song), params: { platform_track_id: "t1", **params }
  end

  it "リンクとアルバムを保存し、編集画面へ戻る" do
    link_song(**album_params, return_to: "/admin/songs/all?page=2")

    expect(response).to redirect_to(edit_admin_song_path(song, return_to: "/admin/songs/all?page=2"))
    expect(song.reload.spotify_link.platform_track_id).to eq("t1")
    expect(song.album).to have_attributes(
      spotify_album_id: "al1", name: "アルバムA", image_url: "https://example.com/a.jpg", release_date: "2024-01-01"
    )
  end

  it "連携済みの曲は、選んだトラックに付け替える" do
    create(:platform_link, song: song, platform_track_id: "old")

    link_song

    expect(song.platform_links.reload.sole.platform_track_id).to eq("t1")
  end

  it "照合失敗の記録も消える" do
    create(:platform_link_attempt, song: song)

    link_song

    expect(song.platform_link_attempts.reload).to be_empty
  end

  it "Spotify ID の無いアーティストにだけ ID を補完する" do
    link_song(artist_spotify_id: "ar1")
    expect(artist.reload.spotify_artist_id).to eq("ar1")

    link_song(artist_spotify_id: "ar2")
    expect(artist.reload.spotify_artist_id).to eq("ar1")
  end

  it "管理者以外は連携できない" do
    sign_in create(:user)

    link_song

    expect(song.reload.spotify_link).to be_nil
  end
end
