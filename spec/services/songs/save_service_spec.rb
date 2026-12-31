require "rails_helper"

RSpec.describe Songs::SaveService do
  let(:user) { create(:user, :admin) }
  let(:song) { create(:song) }

  def call(anime_entries: nil, series_entries: nil, **options)
    described_class.call(song:, artist_id: song.artist_id, anime_entries:, series_entries:, user:, **options)
  end

  # アニメとシリーズで同じ規則になることを、同じ例で確かめる
  [
    { factory: :anime, link: :anime_song, association: :anime_songs, key: :anime_id, entries: :anime_entries, other: :series_song },
    { factory: :anime_series, link: :series_song, association: :series_songs, key: :anime_series_id, entries: :series_entries, other: :anime_song }
  ].each do |target|
    describe target[:association].to_s do
      let(:kept) { create(target[:factory]) }
      let(:removed) { create(target[:factory]) }
      let(:added) { create(target[:factory]) }

      before do
        create(target[:link], song:, target[:factory] => kept, song_type: :op)
        create(target[:link], song:, target[:factory] => removed, song_type: :ed)
        song.reload
      end

      define_method(:save_with) { |entries, **options| call(target[:entries] => entries, **options) }
      define_method(:entry) { |record, type| { target[:key] => record.id.to_s, song_type: type } }
      define_method(:links) { song.public_send(target[:association]).reload.map { |link| [ link.public_send(target[:key]), link.song_type ] } }

      it "nil なら紐づけを変えない" do
        save_with(nil)
        expect(links).to contain_exactly([ kept.id, "op" ], [ removed.id, "ed" ])
      end

      it "空配列なら全部外し、もう一方の紐づけは変えない" do
        create(target[:other], song:)
        save_with([])
        expect(links).to be_empty
        expect(song.anime_songs.reload.size + song.series_songs.reload.size).to eq 1
      end

      it "配列なら差分だけを反映する（残すものは作り直さない）" do
        id = song.public_send(target[:association]).find_by(target[:key] => kept.id).id
        save_with([ entry(kept, "insert"), entry(added, "image") ])
        expect(links).to contain_exactly([ kept.id, "insert" ], [ added.id, "image" ])
        expect(song.public_send(target[:association]).find_by(target[:key] => kept.id).id).to eq id
      end

      it "対象が空の行は無視し、種別が空なら OP、同じ対象が重なれば後の行を使う" do
        save_with([ { target[:key] => "", song_type: "ed" }, entry(kept, "ed"), entry(kept, "other"), entry(added, "") ])
        expect(links).to contain_exactly([ kept.id, "other" ], [ added.id, "op" ])
      end

      it "additive なら追加だけを行い、既存の種別も紐づけも変えない" do
        save_with([ entry(kept, "insert"), entry(added, "image") ], additive: true)
        expect(links).to contain_exactly([ kept.id, "op" ], [ removed.id, "ed" ], [ added.id, "image" ])
      end
    end
  end

  it "最後の編集者は、additive で保存済みの曲のときだけ変えない" do
    call(additive: true)
    expect(song.reload.updated_by_user).to be_nil

    call
    expect(song.reload.updated_by_user).to eq user
  end

  it "アーティストが見つからなければ、紐づけも保存せずエラーを持つ曲を返す" do
    result = described_class.call(song:, artist_id: 0, anime_entries: [ { anime_id: create(:anime).id, song_type: "op" } ], series_entries: nil, user:)

    expect(result.errors).to be_present
    expect(song.anime_songs.reload).to be_empty
  end
end
