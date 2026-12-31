require "rails_helper"

RSpec.describe Artists::SameCharacterFinder do
  describe described_class::Key do
    def same?(a, b) = described_class.for_name(a).same_character?(described_class.for_name(b))

    it "かっこの外の名前が同じで、声優名が食い違わなければ同じキャラクターとみなす" do
      expect(same?("甲（声優A）", "甲")).to be true
      expect(same?("甲（声優A）", "甲 (CV: 声優 A)")).to be true
      expect(same?("甲（声優A、声優B）", "甲（声優B）")).to be true
      expect(same?("甲（声優A）", "甲（声優B）")).to be false
      expect(same?("甲（声優A）", "乙（声優A）")).to be false
    end

    it "先頭のかっこや、名前に含まれる CV は声優名とみなさない" do
      expect(described_class.for_name("(K)NoW_NAME")).to have_attributes(base: "(k)now_name", voices: [])
      expect(described_class.for_name("MCV（声優A）")).to have_attributes(base: "mcv", voices: [ "声優a" ])
      expect(described_class.for_name("（声優A）")).to have_attributes(base: "(声優a)", voices: [])
    end
  end

  describe "#untouched_people" do
    let(:series) { create(:anime_series) }
    let(:anime) { create(:anime, anime_series: series) }
    let(:finder) { described_class.new(name: "甲", anime_id: anime.id) }
    let!(:person) { create(:artist, name: "甲（声優A）") }

    it "同じシリーズの別の作品の曲・シリーズに直接付いた曲・連名だけで歌った曲の歌手を拾う" do
      create(:anime_song, anime: create(:anime, anime_series: series), song: create(:song, artist: person))
      by_series = create(:artist, name: "甲（声優B）")
      create(:series_song, anime_series: series, song: create(:song, artist: by_series))
      by_joint = create(:artist, name: "甲（声優C）")
      joint = create(:artist, artist_type: :joint)
      ArtistRelation.create!(from_artist: by_joint, to_artist: joint, relation_type: :credited_in)
      create(:anime_song, anime:, song: create(:song, artist: joint))

      expect(finder.untouched_people).to contain_exactly(person, by_series, by_joint)
    end

    it "別の作品の曲しか無い個人と、種別を調べ終えた個人は拾わない" do
      create(:anime_song, song: create(:song, artist: person))
      classified = create(:artist, name: "甲（声優B）", classified_at: Time.current)
      create(:anime_song, anime:, song: create(:song, artist: classified))

      expect(finder.untouched_people).to be_empty
    end
  end
end
