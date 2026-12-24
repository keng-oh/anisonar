require "rails_helper"

RSpec.describe "ページごとの title・description・OGP・canonical", type: :request do
  let(:doc) { Nokogiri::HTML(response.body) }
  let(:base) { "http://www.example.com" }

  def meta(name) = doc.at_css(%(meta[name="#{name}"]))&.[]("content")
  def og(prop) = doc.at_css(%(meta[property="#{prop}"]))&.[]("content")
  def canonical = doc.at_css('link[rel="canonical"]')&.[]("href")

  def shelf_song(anime)
    song = create(:song)
    song.platform_links.create!(platform: :spotify, platform_track_id: "track-#{song.id}")
    AnimeSong.create!(anime: anime, song: song, song_type: :op)
  end

  describe "アニメ詳細" do
    it "カバー画像があれば og:image に使う" do
      anime = create(:anime, title: "テスト作品", season: "2024-spring", cover_image_url: "https://cdn.example.com/cover.jpg")
      get anime_path(anime, foo: "bar")

      expect(doc.at_css("title").text).to eq "テスト作品 | Anisonar"
      expect(meta("description")).to include("テスト作品")
      expect(og("og:image")).to eq "https://cdn.example.com/cover.jpg"
      expect(canonical).to eq "#{base}/animes/#{anime.id}"
      expect(og("og:url")).to eq canonical
      expect(og("og:title")).to eq "テスト作品 | Anisonar"
      expect(og("og:type")).to eq "website"
      expect(og("og:site_name")).to eq "Anisonar"
      expect(meta("twitter:card")).to eq "summary"
    end

    it "カバー画像が無ければサイト共通の画像を使う" do
      anime = create(:anime, cover_image_url: nil)
      get anime_path(anime)

      expect(og("og:image")).to eq "#{base}/icon.png"
    end
  end

  it "シリーズ詳細" do
    series = create(:anime_series, name: "テストシリーズ")
    get anime_series_path(series, page: 2)

    expect(meta("description")).to include("テストシリーズ")
    expect(og("og:image")).to eq "#{base}/icon.png"
    expect(canonical).to eq "#{base}/anime_series/#{series.id}"
  end

  it "アニメ一覧は、クエリがあっても canonical は /animes" do
    [ "/animes", "/animes?q=xxx", "/animes?season=2025-spring", "/animes?page=2" ].each do |path|
      get path
      expect(canonical).to eq "#{base}/animes"
      expect(og("og:url")).to eq "#{base}/animes"
      expect(meta("description")).to be_present
    end
  end

  describe "トップ" do
    before do
      shelf_song(create(:anime, season: "2024-spring"))
      shelf_song(create(:anime, season: "2023-spring"))
    end

    it "最も新しい年（指定なし・不正・曲の無い年を含む）は / にまとめる" do
      [ "/", "/?year=2024", "/?year=1999", "/?year=abc" ].each do |path|
        get path
        expect(canonical).to eq "#{base}/"
        expect(og("og:url")).to eq "#{base}/"
        expect(doc.at_css("title").text).to eq "Anisonar | アニメの主題歌を、ジャケットから"
        expect(meta("description")).to start_with("アニメの主題歌（OP・ED）や挿入歌を")
      end
    end

    it "それ以外の年は年入りの title・description と /?year=<年> の canonical" do
      get "/?year=2023"

      expect(canonical).to eq "#{base}/?year=2023"
      expect(og("og:url")).to eq "#{base}/?year=2023"
      expect(doc.at_css("title").text).to eq "2023年のアニメ主題歌 | Anisonar"
      expect(meta("description")).to start_with("2023年に放送されたアニメの主題歌（OP・ED）を、")
    end
  end

  it "曲が1曲も無いトップ" do
    get "/"

    expect(canonical).to eq "#{base}/"
    expect(doc.at_css("title").text).to eq "Anisonar | アニメの主題歌を、ジャケットから"
  end

  it "ログイン画面には出さない" do
    get new_user_session_path

    expect(meta("description")).to be_nil
    expect(og("og:title")).to be_nil
    expect(canonical).to be_nil
  end

  it "/shelf_songs の断片に meta は含まれない" do
    get shelf_songs_path

    expect(response.body).not_to include("<meta")
  end
end
