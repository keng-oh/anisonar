require "rails_helper"

RSpec.describe Animes::WorkSearch do
  let(:series) { create(:anime_series, name: "星空シリーズ", name_en: "Starry") }

  def search(**) = described_class.new(**).then { |search| search.cards(search.relation) }
  def titles(**) = search(**).map(&:title)

  def anime_with_song(**attributes) = create(:anime, **attributes).tap { |anime| create(:anime_song, anime:) }

  it "同じシリーズの作品を 1 枚にまとめ、シリーズの無い作品はそのまま出す。人気の順に並べる" do
    anime_with_song(title: "星空 1期", anime_series: series, watchers_count: 10)
    anime_with_song(title: "星空 2期", anime_series: series, watchers_count: 30)
    anime_with_song(title: "単発A", watchers_count: 20)
    anime_with_song(title: "単発B", watchers_count: 40)

    expect(titles).to eq(%w[単発B 星空シリーズ 単発A])
  end

  it "作品数はシリーズの全作品、曲数は重複を除いてシリーズ共通の曲も数える" do
    first = anime_with_song(title: "1期", anime_series: series)
    second = anime_with_song(title: "2期", anime_series: series)
    create(:anime, title: "曲の無い期", anime_series: series)
    create(:anime_song, anime: second, song: first.songs.first)
    create(:series_song, anime_series: series)
    create(:series_song, anime_series: series, song: first.songs.first)

    card = search(q: "1期").sole
    expect(card.series).to eq(series)
    expect(card.animes.size).to eq(3)
    expect(card.songs_count).to eq(3)
  end

  it "作品が 1 件だけのシリーズは、作品として出す" do
    anime = anime_with_song(title: "ひとつだけ", anime_series: series)
    create(:series_song, anime_series: series)

    expect(search.sole).to have_attributes(series: nil, anime:, title: "ひとつだけ", songs_count: 2)
  end

  it "期の名前・シリーズの名前・英題のどれでも見つかる。曲の無い期の名前でもよい" do
    anime_with_song(title: "1期", anime_series: series)
    create(:anime, title: "番外編", title_en: "Extra", anime_series: series)
    anime_with_song(title: "関係の無い作品")

    [ "1期", "番外編", "extra", "星空", "starry" ].each { |q| expect(titles(q:)).to eq(%w[星空シリーズ]) }
    expect(titles(q: "100%")).to be_empty
  end

  it "自身にもシリーズにも曲が無い作品は出さない" do
    create(:anime, title: "曲なし")
    create_list(:anime, 2, anime_series: series)

    expect(search).to be_empty
  end

  it "放送時期で絞ると、まとめずにその時期の作品を出す" do
    anime_with_song(title: "1期", anime_series: series, season: "2024-spring")
    second = anime_with_song(title: "2期", anime_series: series, season: "2025-spring")
    create(:anime, title: "曲の無い作品", season: "2025-spring")

    expect(search(season: "2025-spring").sole).to have_attributes(series: nil, anime: second, songs_count: 1)
    expect(titles(q: "星空", season: "2025-spring")).to eq(%w[2期])
    expect(titles(q: "1期", season: "2025-spring")).to be_empty
  end

  it "画像は条件に合った作品のもの。無ければシリーズの最初の期から順に探す" do
    anime_with_song(title: "3期", anime_series: series, season: "2025-spring", cover_image_url: "https://img.test/3")
    anime_with_song(title: "2期", anime_series: series, season: "2024-spring", cover_image_url: "https://img.test/2")
    anime_with_song(title: "1期", anime_series: series, season: "2023-spring")

    expect(search(q: "3期").sole.cover_image_url).to eq("https://img.test/3")
    expect(search(q: "1期").sole.cover_image_url).to eq("https://img.test/2")
  end
end
