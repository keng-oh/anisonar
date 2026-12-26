require 'rails_helper'

RSpec.describe Spotify::TrackLinker do
  let(:song) { create(:song) }
  let(:album_attributes) do
    { spotify_album_id: "al1", name: "アルバムA", image_url: "https://example.com/a.jpg", release_date: "2024-01-01" }
  end

  it "リンクとアルバムを保存し、リンクを返す" do
    link = described_class.call(song: song, track_id: "t1", album_attributes: album_attributes)

    expect(link).to eq(song.reload.spotify_link)
    expect(link.platform_track_id).to eq("t1")
    expect(song.album).to have_attributes(album_attributes)
  end

  it "登録済みのアルバムは使い回し、内容を上書きしない" do
    album = Album.create!(spotify_album_id: "al1", name: "登録済みの名前")

    described_class.call(song: song, track_id: "t1", album_attributes: album_attributes)

    expect(song.reload.album).to eq(album)
    expect(album.reload.name).to eq("登録済みの名前")
  end

  it "アルバムの指定が無い・ID か名前が欠けているときは、今のアルバムを変えない" do
    album = Album.create!(spotify_album_id: "current", name: "今のアルバム")
    song.update!(album: album)

    [ nil, {}, album_attributes.merge(spotify_album_id: ""), album_attributes.merge(name: nil) ].each do |attributes|
      described_class.call(song: song, track_id: "t1", album_attributes: attributes)
      expect(song.reload.album).to eq(album)
    end
    expect(Album.count).to eq(1)
  end

  it "既存のリンクは付け替え、Spotify の照合失敗の記録だけを消す" do
    create(:platform_link, song: song, platform_track_id: "old")
    create(:platform_link_attempt, song: song)
    other = create(:platform_link_attempt, song: song, platform: :apple_music)

    described_class.call(song: song, track_id: "t1")

    expect(song.platform_links.reload.sole.platform_track_id).to eq("t1")
    expect(song.platform_link_attempts.reload).to contain_exactly(other)
  end

  it "リンクを保存できないときは、アルバムも失敗の記録も変えない" do
    create(:platform_link_attempt, song: song)

    expect {
      described_class.call(song: song, track_id: nil, album_attributes: album_attributes)
    }.to raise_error(ActiveRecord::RecordInvalid)

    expect(song.reload.album).to be_nil
    expect(song.platform_link_attempts.count).to eq(1)
  end
end
