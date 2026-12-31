require "rails_helper"

RSpec.describe "アニメのページ", type: :request do
  let(:doc) { response.parsed_body }
  let(:series) { create(:anime_series, name: "テストシリーズ") }
  let(:anime) { create(:anime, title: "1期", anime_series: series, season: "2024-winter") }

  def headings = doc.css("main h2").map(&:text)

  it "曲を種別ごとに分け、曲数を出す" do
    create(:anime_song, anime:, song_type: :ed)
    create(:anime_song, anime:, song_type: :op)
    create(:anime_song, anime:, song_type: :insert)
    get anime_path(anime)

    expect(headings).to eq(%w[オープニング エンディング 挿入歌])
    expect(doc.at_css("main").text).to include("TV・2024年冬・3曲")
  end

  it "シリーズ共通の曲しか無い作品でも、区別できる形で曲を出す" do
    create(:series_song, anime_series: series, song: create(:song, title: "共通の曲"))
    get anime_path(anime)

    expect(doc.at_css("main li").text).to include("共通の曲", "シリーズ共通")
    expect(doc.text).not_to include("楽曲情報はまだ登録されていません")
  end

  it "曲が無ければ、その旨を出す" do
    get anime_path(anime)
    expect(doc.text).to include("楽曲情報はまだ登録されていません")
  end

  it "種別ごとに 5 曲までは全部出し、6 曲目からは開いて見せる" do
    create_list(:anime_song, 5, anime:, song_type: :op)
    create_list(:anime_song, 7, anime:, song_type: :ed)
    get anime_path(anime)

    op, ed = doc.css("main section").to_a
    expect(op.css("li").size).to eq(5)
    expect(op.at_css("details")).to be_nil
    expect(ed.css("> ul > li").size).to eq(5)
    expect(ed.css("details li").size).to eq(2)
    expect(ed.at_css("summary").text).to include("残り 2 曲を表示")
  end

  it "Spotify のリンクがある曲はリンクを、無い曲はその旨を出す" do
    linked = create(:anime_song, anime:, song_type: :op).song
    create(:platform_link, song: linked, platform_track_id: "abc")
    create(:anime_song, anime:, song_type: :ed)
    get anime_path(anime)

    op, ed = doc.css("main section").to_a
    expect(op.at_css("a")["href"]).to eq("https://open.spotify.com/track/abc")
    expect(op.text).not_to include("Spotify になし")
    expect(ed.at_css("a")).to be_nil
    expect(ed.text).to include("Spotify になし")
  end

  it "Spotify のリンクがある曲だけに、下のプレーヤーで流すための曲の ID を付ける" do
    linked = create(:anime_song, anime:, song_type: :op).song
    create(:platform_link, song: linked, platform_track_id: "abc")
    create(:anime_song, anime:, song_type: :ed)
    get anime_path(anime)

    expect(doc.css("[data-play-track]").map { |a| a["data-play-track"] }).to eq([ "abc" ])
    expect(doc.at_css("[data-play-track]")["aria-label"]).to eq("#{linked.title}を聴く")
    expect(doc.css("[x-data=songPlayer]").size).to eq(1)
  end

  it "曲の無い作品には、プレーヤーを置かない" do
    get anime_path(anime)

    expect(doc.at_css("[x-data=songPlayer]")).to be_nil
  end

  it "同じシリーズの次の作品へ進める。最後の作品とシリーズの無い作品には出さない" do
    last = create(:anime, title: "2期", anime_series: series, season: "2024-autumn")

    get anime_path(anime)
    expect(doc.at_css("[data-next-anime]")["href"]).to eq(anime_path(last))

    [ last, create(:anime) ].each do |other|
      get anime_path(other)
      expect(response.parsed_body.at_css("[data-next-anime]")).to be_nil
    end
  end

  it "作品の画像があるときだけ、背景に敷く" do
    get anime_path(anime)
    expect(doc.at_css("[data-backdrop]")).to be_nil

    anime.update!(cover_image_url: "https://cdn.example.com/cover.jpg")
    get anime_path(anime)
    expect(response.parsed_body.at_css("[data-backdrop] img")["src"]).to eq("https://cdn.example.com/cover.jpg")
  end

  it "曲が増えても、クエリの数は増えない" do
    add = -> {
      song = create(:song, album: Album.create!(name: "アルバム", spotify_album_id: SecureRandom.hex))
      create(:platform_link, song:)
      create(:anime_song, anime:, song:)
      create(:series_song, anime_series: series)
    }
    count = -> {
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get anime_path(anime) }
      queries
    }
    add.call
    count.call
    before = count.call
    3.times { add.call }

    expect(count.call).to eq(before)
  end
end
