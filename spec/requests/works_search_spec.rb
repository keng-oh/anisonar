require "rails_helper"

RSpec.describe "作品を探すページ", type: :request do
  let(:doc) { response.parsed_body }
  let(:series) { create(:anime_series, name: "星空シリーズ") }
  let!(:first) { create(:anime, title: "星空 1期", anime_series: series, season: "2024-spring", watchers_count: 2) }
  let!(:second) { create(:anime, title: "星空 2期", anime_series: series, season: "2025-autumn", watchers_count: 1) }
  let!(:single) { create(:anime, title: "海辺", season: "2025-winter") }

  before { [ first, second, single ].each { |anime| create(:anime_song, anime:) } }

  def cards = doc.css("main ul li > a").map { |a| [ a["href"], a.css("span > span").map { |span| span.text.strip }.last(3) ] }
  def link(text) = doc.css("main a").find { |a| a.text.strip == text }&.[]("href")

  it "シリーズは放送年・作品数・曲数を出してシリーズのページへ、単独の作品はアニメのページへ進む" do
    get animes_path

    expect(cards).to eq([
      [ anime_series_path(series), [ "星空シリーズ", "2024〜2025年", "2作品・2曲" ] ],
      [ anime_path(single), [ "海辺", "2025年冬", "1曲" ] ]
    ])
  end

  it "放送時期で絞ると、その時期の作品からアニメのページへ直接進む" do
    get animes_path(season: "2025-autumn")

    expect(cards).to eq([ [ anime_path(second), [ "星空 2期", "2025年秋", "1曲" ] ] ])
    expect(doc.at_css("select option[selected]")["value"]).to eq("2025-autumn")
  end

  it "放送時期の選択肢は新しい順に並ぶ" do
    get animes_path
    expect(doc.css("select option").map(&:text)).to eq(%w[すべて 2025年秋 2025年冬 2024年春])
  end

  it "放送時期は選ぶだけで検索できる" do
    get animes_path
    expect(doc.at_css("main form")["x-data"]).to eq("")
    expect(doc.at_css("main form select")["x-on:change"]).to eq("$root.requestSubmit()")
  end

  it "見つからなければ、その旨を出す。文字列でない条件は無視する" do
    get animes_path(q: "無い作品")
    expect(doc.at_css("main").text).to include("作品が見つかりませんでした")

    get animes_path(q: { a: "b" }, season: [ "x" ])
    expect(response.parsed_body.css("main ul li").size).to eq(2)
  end

  describe "作品のページから戻る" do
    it "検索の条件とページを保ったまま戻れる" do
      get animes_path(q: "星空", season: "2025-autumn", page: 1)

      [ anime_path(second), anime_path(single), anime_series_path(series) ].each do |path|
        get path
        expect(response.parsed_body.css("main a").find { |a| a.text.strip == "検索結果" }["href"])
          .to eq(animes_path(q: "星空", season: "2025-autumn", page: 1))
      end
    end

    it "条件を付けずに開き直すと、前の条件は消える" do
      get animes_path(q: "星空")
      get animes_path
      get anime_series_path(series)

      expect(link("作品を探す")).to eq(animes_path)
    end

    it "検索していなければ、シリーズの作品からはシリーズのページへだけ戻る" do
      get anime_path(second)

      expect(link("星空シリーズ")).to eq(anime_series_path(series))
      expect(link("作品を探す")).to be_nil
    end

    it "先読みされただけの検索ページでは、条件を上書きしない" do
      get animes_path(q: "星空")
      get animes_path, headers: { "X-Sec-Purpose" => "prefetch" }
      get anime_series_path(series)

      expect(link("検索結果")).to eq(animes_path(q: "星空"))
    end

    it "とても長い検索語でも表示できる" do
      get animes_path(q: "星" * 5000)
      expect(response).to have_http_status(:ok)
    end
  end

  it "作品が増えても、クエリの数は増えない" do
    count = -> {
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get animes_path }
      queries
    }
    count.call
    before = count.call
    3.times do
      other = create(:anime_series)
      create_list(:anime, 2, anime_series: other).each { |anime| create(:anime_song, anime:) }
      create(:anime_song)
    end

    expect(count.call).to eq(before)
  end
end
