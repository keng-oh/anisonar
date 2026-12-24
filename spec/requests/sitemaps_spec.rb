require "rails_helper"

RSpec.describe "sitemap", type: :request do
  NS = { "s" => "http://www.sitemaps.org/schemas/sitemap/0.9" }.freeze

  def locs(path)
    get path
    expect(response).to have_http_status(:ok)
    Nokogiri::XML(response.body).xpath("//s:loc", NS).map(&:text)
  end

  def with_spotify(song) = create(:platform_link, song: song)

  it "sitemap index が子 sitemap の絶対 URL を列挙する" do
    create(:anime_song)
    create(:series_song)

    urls = locs("/sitemap.xml")

    expect(urls).to include(
      "http://www.example.com/sitemaps/pages/1.xml",
      "http://www.example.com/sitemaps/animes/1.xml",
      "http://www.example.com/sitemaps/anime_series/1.xml"
    )
    expect(Nokogiri::XML(response.body).xpath("//s:sitemap/s:lastmod", NS)).not_to be_empty
  end

  describe "animes" do
    it "anime_songs のあるアニメだけを lastmod 付きで載せる" do
      anime_song = create(:anime_song)
      create(:anime)
      series_only = create(:anime, anime_series: create(:series_song).anime_series)

      urls = locs("/sitemaps/animes/1.xml")

      expect(urls).to eq([ "http://www.example.com/animes/#{anime_song.anime_id}" ])
      expect(urls).not_to include("http://www.example.com/animes/#{series_only.id}")
      expect(Nokogiri::XML(response.body).xpath("//s:url/s:lastmod", NS).size).to eq(1)
    end

    it "アニメより後に更新された anime_song の updated_at を lastmod にする" do
      anime_song = create(:anime_song)
      later = 1.day.from_now.change(usec: 0)
      anime_song.update_columns(updated_at: later)

      get "/sitemaps/animes/1.xml"

      lastmod = Nokogiri::XML(response.body).at_xpath("//s:lastmod", NS).text
      expect(Time.zone.parse(lastmod)).to eq(later)
    end

    it "PER_PAGE ごとにページを分け、範囲外は 404" do
      stub_const("Sitemap::Entries::PER_PAGE", 1)
      create_list(:anime_song, 2)

      expect(locs("/sitemap.xml").grep(/animes/).size).to eq(2)
      expect(locs("/sitemaps/animes/1.xml").size).to eq(1)
      expect(locs("/sitemaps/animes/2.xml").size).to eq(1)

      get "/sitemaps/animes/3.xml"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "anime_series" do
    it "シリーズ共通曲があるシリーズと、シリーズ内アニメに曲があるシリーズだけを載せる" do
      common = create(:series_song).anime_series
      via_anime = create(:anime_song, anime: create(:anime, anime_series: create(:anime_series))).anime.anime_series
      empty = create(:anime_series)

      urls = locs("/sitemaps/anime_series/1.xml")

      expect(urls).to contain_exactly(
        "http://www.example.com/anime_series/#{common.id}",
        "http://www.example.com/anime_series/#{via_anime.id}"
      )
      expect(urls).not_to include("http://www.example.com/anime_series/#{empty.id}")
    end
  end

  describe "pages" do
    it "トップとアニメ一覧を載せ、/shelf_songs は載せない" do
      urls = locs("/sitemaps/pages/1.xml")

      expect(urls).to include("http://www.example.com/", "http://www.example.com/animes")
      expect(urls.grep(/shelf_songs/)).to be_empty
      expect(urls.grep(/year=/)).to be_empty
    end

    it "最新の年を除く、曲のある年のトップを載せる" do
      create(:anime_song, anime: create(:anime, season: "2023-spring")).tap { |as| with_spotify(as.song) }
      create(:anime_song, anime: create(:anime, season: "2024-fall")).tap { |as| with_spotify(as.song) }

      urls = locs("/sitemaps/pages/1.xml")

      expect(urls).to include("http://www.example.com/?year=2023", "http://www.example.com/")
      expect(urls).not_to include("http://www.example.com/?year=2024")
    end
  end

  it "未知の種類は 404" do
    get "/sitemaps/songs/1.xml"

    expect(response).to have_http_status(:not_found)
  end
end
