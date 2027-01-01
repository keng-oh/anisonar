require "rails_helper"

RSpec.describe "シリーズのページ", type: :request do
  let(:doc) { response.parsed_body }
  let(:series) { create(:anime_series, name: "星空") }

  def anime(title, **) = create(:anime, title:, anime_series: series, **)
  def section(record) = doc.at_css("#anime-#{record.id}")

  it "作品を時系列で並べる。曲の無い作品は最後にまとめる" do
    unknown = anime("時期未設定の作品", season: nil)
    autumn = anime("秋の作品", season: "2025-autumn")
    songless = anime("曲の無い作品", season: "2024-winter")
    winter = anime("冬の作品", season: "2025-winter")
    [ unknown, autumn, winter ].each { |record| create(:anime_song, anime: record) }

    get anime_series_path(series)

    expect(doc.css("main a[href^='/animes/']").map { |a| a["href"] }).to eq([ winter, autumn, unknown, songless ].map { |record| anime_path(record) })
    expect(doc.css("main h2").last.text).to eq("曲がまだ登録されていない作品")
    expect(section(songless)).to be_nil
  end

  it "作品ごとに OP・ED をすべて出し、ほかの曲は数だけを出してアニメのページへ進める" do
    record = anime("星空 1期", season: "2025-spring")
    create_list(:anime_song, 2, anime: record, song_type: :insert)
    create(:anime_song, anime: record, song_type: :ed)
    create_list(:anime_song, 7, anime: record, song_type: :op)
    get anime_series_path(series)

    expect(section(record).at_css("h2").text.split).to eq(%w[星空 1期 2025年春])
    expect(section(record).css("li p > span").map(&:text)).to eq([ "OP" ] * 7 + [ "ED" ])
    expect(section(record).css("a").last).to have_attributes(text: "挿入歌・サントラなど 2曲を見る")
    expect(section(record).css("a").last["href"]).to eq(anime_path(record))
  end

  it "作品の曲もシリーズ共通の曲も、下のプレーヤーで流せる" do
    [ create(:anime_song, anime: anime("1期")), create(:series_song, anime_series: series) ].zip(%w[abc def]) do |link, id|
      create(:platform_link, song: link.song, platform_track_id: id)
    end
    get anime_series_path(series)

    expect(doc.css("[data-play-track]").map { |a| a["data-play-track"] }).to eq(%w[abc def])
    expect(doc.css("[x-data=songPlayer]").size).to eq(1)
  end

  it "OP・ED が無く、ほかの曲だけがある作品からも、曲へたどれる" do
    record = anime("劇場版")
    create(:anime_song, anime: record, song_type: :image)
    get anime_series_path(series)

    expect(section(record).css("li")).to be_empty
    expect(section(record).text).to include("挿入歌・サントラなど 1曲を見る")
  end

  it "シリーズ共通の曲を種別付きで出す。6 曲目からは開いて見せる" do
    create_list(:series_song, 6, anime_series: series, song_type: :soundtrack)
    create(:series_song, anime_series: series, song_type: :op)
    get anime_series_path(series)

    shared = doc.at_css("#shared")
    expect(shared.css("li").size).to eq(7)
    expect(shared.at_css("li p > span").text).to eq("OP")
    expect(shared.at_css("summary").text).to include("残り 2 曲を表示")
  end

  it "上のボタンの移動先が、ページの中にある" do
    records = [ anime("星空", season: "2024-spring"), anime("星空 Season 2", season: "2025-spring") ]
    records.each { |record| create(:anime_song, anime: record) }
    create(:series_song, anime_series: series)
    get anime_series_path(series)

    links = doc.css("main nav a")
    expect(links.map(&:text)).to eq([ "星空", "Season 2", "シリーズ共通" ])
    links.each { |link| expect(doc.at_css(link["href"])).to be_present }
  end

  it "放送年・作品数・重複を除いた曲数を出す" do
    song = create(:anime_song, anime: anime("1期", season: "2013-spring")).song
    create(:anime_song, anime: anime("2期", season: "2023-spring"), song:)
    create(:series_song, anime_series: series, song:)
    create(:series_song, anime_series: series)
    get anime_series_path(series)

    expect(doc.at_css("h1 + p").text).to eq("2013〜2023年・2作品・2曲")
  end

  it "作品も曲も無いシリーズでも表示できる" do
    get anime_series_path(series)

    expect(response).to have_http_status(:ok)
    expect(doc.at_css("main nav")).to be_nil
  end

  it "作品や曲が増えても、クエリの数は増えない" do
    add = -> {
      song = create(:song, album: Album.create!(name: "アルバム", spotify_album_id: SecureRandom.hex))
      create(:platform_link, song:)
      create(:anime_song, anime: anime("作品"), song:)
      create(:series_song, anime_series: series, song:)
    }
    count = -> {
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get anime_series_path(series) }
      queries
    }
    add.call
    count.call
    before = count.call
    3.times { add.call }

    expect(count.call).to eq(before)
  end
end
