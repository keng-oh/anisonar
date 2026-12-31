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

  describe "lastmod" do
    let(:later) { 1.day.from_now.change(usec: 0) }
    let(:album) { Album.create!(spotify_album_id: "album1", name: "アルバム") }
    let(:song) { create(:song, album: album) }
    let!(:platform_link) { create(:platform_link, song: song) }

    # loc の末尾（"animes/1" など）=> lastmod
    def lastmods(path)
      get path
      Nokogiri::XML(response.body).xpath("//s:url | //s:sitemap", NS).to_h do |node|
        [ node.at_xpath("s:loc", NS).text.delete_prefix("http://www.example.com/"), Time.zone.parse(node.at_xpath("s:lastmod", NS).text) ]
      end
    end

    { "曲" => -> { song }, "アーティスト" => -> { song.artist }, "アルバム" => -> { album }, "配信リンク" => -> { platform_link } }.each do |name, record|
      it "#{name}の更新を、その曲が載っている作品・シリーズと固定ページだけに反映する" do
        in_series = create(:anime_song, song: song, anime: create(:anime, anime_series: create(:anime_series))).anime
        shared = create(:series_song, song: song).anime_series
        other = create(:anime_song, anime: create(:anime, anime_series: create(:anime_series))).anime
        instance_exec(&record).update_columns(updated_at: later)

        animes = lastmods("/sitemaps/animes/1.xml")
        series = lastmods("/sitemaps/anime_series/1.xml")

        expect(animes["animes/#{in_series.id}"]).to eq(later)
        expect(animes["animes/#{other.id}"]).to be < later
        expect(series["anime_series/#{in_series.anime_series_id}"]).to eq(later)
        expect(series["anime_series/#{shared.id}"]).to eq(later)
        expect(series["anime_series/#{other.anime_series_id}"]).to be < later
        expect(lastmods("/sitemaps/pages/1.xml").values).to all(eq(later))
      end
    end

    it "sitemap index の lastmod は、それぞれの子 sitemap の中の最大値になる" do
      stub_const("Sitemap::Entries::PER_PAGE", 1)
      first, second = create_list(:anime_song, 2).map(&:anime)
      create(:series_song)
      first.update_columns(updated_at: later)
      second.update_columns(updated_at: later + 1.hour)

      index = lastmods("/sitemap.xml")

      expect(index["sitemaps/animes/1.xml"]).to eq(later)
      expect(index["sitemaps/animes/2.xml"]).to eq(later + 1.hour)
      expect(index.keys).to include("sitemaps/pages/1.xml", "sitemaps/anime_series/1.xml")
      index.each { |path, lastmod| expect(lastmod).to eq(lastmods("/#{path}").values.max) }
    end

    it "曲が無くても sitemap index と固定ページを出す" do
      PlatformLink.delete_all
      Song.delete_all

      expect(lastmods("/sitemap.xml").keys).to eq([ "sitemaps/pages/1.xml" ])
      expect(lastmods("/sitemaps/pages/1.xml")).to be_present
    end
  end

  it "未知の種類は 404" do
    get "/sitemaps/songs/1.xml"

    expect(response).to have_http_status(:not_found)
  end
end
