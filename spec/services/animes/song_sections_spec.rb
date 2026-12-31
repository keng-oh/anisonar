require "rails_helper"

RSpec.describe Animes::SongSections do
  let(:series) { create(:anime_series) }
  let(:anime) { create(:anime, anime_series: series) }

  def sections = described_class.call(anime:)

  it "種別を定義順に、その中を登録順に並べ、曲の無い種別は含めない" do
    insert = create(:anime_song, anime:, song_type: :insert).song
    ops = create_list(:anime_song, 2, anime:, song_type: :op).map(&:song)

    expect(sections.map(&:song_type)).to eq(%w[op insert])
    expect(sections.map { |section| section.rows.map(&:song) }).to eq([ ops, [ insert ] ])
  end

  it "シリーズ共通の曲を、同じ種別の作品の曲の後ろに並べる" do
    shared = create(:series_song, anime_series: series, song_type: :op).song
    own = create(:anime_song, anime:, song_type: :op).song

    expect(sections.sole.rows.map { |row| [ row.song, row.shared ] }).to eq([ [ own, false ], [ shared, true ] ])
  end

  it "作品にも付いている共通の曲は、作品の曲として 1 回だけ出す" do
    own = create(:anime_song, anime:, song_type: :ed).song
    create(:series_song, anime_series: series, song: own, song_type: :op)

    expect(sections.map(&:song_type)).to eq(%w[ed])
    expect(sections.sole.rows.map(&:shared)).to eq([ false ])
  end

  it "シリーズの無い作品に、ほかのシリーズの共通の曲を出さない" do
    create(:series_song)
    expect(described_class.call(anime: create(:anime))).to eq([])
  end
end
