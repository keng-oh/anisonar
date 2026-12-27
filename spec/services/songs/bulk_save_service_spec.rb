require 'rails_helper'

RSpec.describe Songs::BulkSaveService do
  let(:user) { create(:user) }
  let(:artist) { create(:artist) }
  let(:linked_anime) { create(:anime) }
  let(:unlisted_anime) { create(:anime) }
  let(:new_anime) { create(:anime) }
  let(:linked_series) { create(:anime_series) }
  let(:unlisted_series) { create(:anime_series) }
  let(:new_series) { create(:anime_series) }

  let!(:song) do
    create(:song, title: "既存曲", artist: artist).tap do |song|
      create(:anime_song, song: song, anime: linked_anime, song_type: :ed)
      create(:anime_song, song: song, anime: unlisted_anime, song_type: :insert)
      create(:series_song, song: song, anime_series: linked_series, song_type: :image)
      create(:series_song, song: song, anime_series: unlisted_series, song_type: :other)
    end
  end

  def call(**data)
    described_class.call(songs_data: [ { title: "既存曲", artist_id: artist.id, **data } ], user: user)
  end

  def anime_links(record) = record.anime_songs.reload.map { |link| [ link.anime_id, link.song_type ] }
  def series_links(record) = record.series_songs.reload.map { |link| [ link.anime_series_id, link.song_type ] }

  it "無い紐づけだけを追加し、既存の紐づけと種別は変えない" do
    result = call(
      anime_entries: [ { anime_id: linked_anime.id, song_type: "op" }, { anime_id: new_anime.id, song_type: "op" } ],
      series_entries: [ { anime_series_id: linked_series.id, song_type: "op" }, { anime_series_id: new_series.id, song_type: "ed" } ]
    )

    expect(result.saved).to eq([ song ])
    expect(result.failed).to be_empty
    expect(anime_links(song)).to contain_exactly(
      [ linked_anime.id, "ed" ], [ unlisted_anime.id, "insert" ], [ new_anime.id, "op" ]
    )
    expect(series_links(song)).to contain_exactly(
      [ linked_series.id, "image" ], [ unlisted_series.id, "other" ], [ new_series.id, "ed" ]
    )
    expect(song.reload.updated_by_user).to be_nil
  end

  [ nil, [] ].each do |entries|
    it "紐づけが #{entries.inspect} でも既存の紐づけを消さない" do
      expect {
        call(anime_entries: entries, series_entries: entries)
      }.not_to change { [ anime_links(song).sort, series_links(song).sort ] }
    end
  end

  it "新しい曲は紐づけと一緒に作る" do
    result = call(
      title: "新曲",
      anime_entries: [ { anime_id: new_anime.id, song_type: "insert" } ],
      series_entries: [ { anime_series_id: new_series.id, song_type: "ed" } ]
    )

    created = Song.find_by!(title: "新曲")
    expect(result.saved).to eq([ created ])
    expect(created.created_by_user).to eq(user)
    expect(anime_links(created)).to eq([ [ new_anime.id, "insert" ] ])
    expect(series_links(created)).to eq([ [ new_series.id, "ed" ] ])
  end

  it "存在しないアーティストの曲は作らず、失敗として理由を返す" do
    result = nil
    expect { result = call(title: "新曲", artist_id: 0) }.not_to change(Song, :count)

    expect(result.saved).to be_empty
    expect(result.failed.size).to eq(1)
    expect(result.failed.first[:messages]).to include("アーティストを入力してください")
  end
end
