require "rails_helper"

RSpec.describe "Admin の Spotify アルバムの取り込み", type: :request do
  include ActiveJob::TestHelper

  let(:admin) { create(:user, :admin) }
  let(:series) { create(:anime_series) }
  let(:anime) { create(:anime, anime_series: series, title: "対象の作品") }
  let(:standalone) { create(:anime, title: "単独の作品") }
  let(:album_id) { "4aawyAB9vmqN3uQ7FjRGTy" }

  before { sign_in admin }

  def import(target_anime = anime, spotify_album: album_id, song_type: "soundtrack", target: "anime")
    post album_import_admin_anime_path(target_anime), params: { album_import: { spotify_album:, song_type:, target: } }
  end

  def edit_path_pattern(target_anime) = %r{#{Regexp.escape(edit_admin_anime_path(target_anime))}(\?|\z)}

  def page = response.parsed_body

  def import_form(target_anime = anime)
    page.css("form").find { |form| form["action"].to_s.split("?").first == album_import_admin_anime_path(target_anime) }
  end

  def form_value(name) = import_form.at_css("input[name='album_import[#{name}]']")["value"]

  def select_options(name, form = import_form)
    form.css("select[name='album_import[#{name}]'] option").map { |option| option["value"] }
  end

  # 何も選ばれていなければ、ブラウザは先頭の選択肢を送る
  def selected_value(name)
    select = import_form.at_css("select[name='album_import[#{name}]']")
    (select.at_css("option[selected]") || select.at_css("option"))["value"]
  end

  describe "取り込みの実行" do
    it "アルバム ID を指定すると、ジョブを積んで編集画面に戻る" do
      expect { import }.to have_enqueued_job(AlbumImportJob).with(album_id, anime.id, false, "soundtrack", admin.id).exactly(:once)

      expect(response).to redirect_to(edit_path_pattern(anime))
      expect(flash[:notice]).to include("取り込みを開始しました")
      expect(flash[:alert]).to be_blank
    end

    [
      "https://open.spotify.com/album/4aawyAB9vmqN3uQ7FjRGTy",
      "https://open.spotify.com/intl-ja/album/4aawyAB9vmqN3uQ7FjRGTy",
      "https://open.spotify.com/album/4aawyAB9vmqN3uQ7FjRGTy?si=abc123",
      "https://open.spotify.com/intl-ja/album/4aawyAB9vmqN3uQ7FjRGTy?si=abc123"
    ].each do |url|
      it "URL #{url} から ID を取り出す" do
        expect { import(spotify_album: url) }
          .to have_enqueued_job(AlbumImportJob).with(album_id, anime.id, false, "soundtrack", admin.id)
      end
    end

    it "帰属先にシリーズ共通と、指定した種別を渡せる" do
      expect { import(song_type: "image", target: "series") }
        .to have_enqueued_job(AlbumImportJob).with(album_id, anime.id, true, "image", admin.id)
    end

    it "シリーズの無い作品でも、この作品を指定して取り込める" do
      expect { import(standalone) }
        .to have_enqueued_job(AlbumImportJob).with(album_id, standalone.id, false, "soundtrack", admin.id)
    end

    {
      "空" => "",
      "21 文字の ID" => "4aawyAB9vmqN3uQ7FjRGT",
      "23 文字の ID" => "4aawyAB9vmqN3uQ7FjRGTyA",
      "記号を含む ID" => "4aawyAB9vmqN3uQ7FjRG-_",
      "トラックの URL" => "https://open.spotify.com/track/4aawyAB9vmqN3uQ7FjRGTy",
      "別のサイトの URL" => "https://example.com/album/4aawyAB9vmqN3uQ7FjRGTy"
    }.each do |label, value|
      it "#{label}はエラーにして、ジョブを積まない" do
        expect { import(spotify_album: value) }.not_to have_enqueued_job(AlbumImportJob)

        expect(response).to redirect_to(edit_path_pattern(anime))
        expect(flash[:alert]).to be_present
        expect(flash[:notice]).to be_blank
      end
    end

    it "シリーズの無い作品でシリーズ共通を指定するとエラーにして、ジョブを積まない" do
      expect { import(standalone, target: "series") }.not_to have_enqueued_job(AlbumImportJob)

      expect(response).to redirect_to(edit_path_pattern(standalone))
      expect(flash[:alert]).to be_present
    end

    {
      "選択肢に無い種別" => { song_type: "chara_song" },
      "空の種別" => { song_type: "" },
      "選択肢に無い帰属先" => { target: "album" },
      "空の帰属先" => { target: "" }
    }.each do |label, params|
      it "#{label}はエラーにして、ジョブを積まない" do
        expect { import(**params) }.not_to have_enqueued_job(AlbumImportJob)

        expect(response).to redirect_to(edit_path_pattern(anime))
        expect(flash[:alert]).to be_present
        expect(flash[:notice]).to be_blank
      end
    end

    it "管理者でなければ実行できない" do
      sign_in create(:user)

      expect { import }.not_to have_enqueued_job(AlbumImportJob)
      expect(response).to redirect_to(root_path)
    end

    it "ログインしていなければ実行できない" do
      sign_out admin

      expect { import }.not_to have_enqueued_job(AlbumImportJob)
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe "取り込みのフォーム" do
    it "URL か ID・種別・帰属先を指定でき、種別の初期値はサントラ、帰属先はこの作品" do
      get edit_admin_anime_path(anime)

      expect(import_form).to be_present
      expect(import_form["method"]).to eq("post")
      expect(import_form.at_css("input[name='album_import[spotify_album]']")).to be_present
      expect(select_options("song_type")).to match_array(AnimeSong.song_types.keys)
      expect(select_options("target")).to eq(%w[anime series])
      expect(selected_value("song_type")).to eq("soundtrack")
      expect(selected_value("target")).to eq("anime")
    end

    it "シリーズの無い作品では、帰属先はこの作品だけ" do
      get edit_admin_anime_path(standalone)

      expect(select_options("target", import_form(standalone))).to eq(%w[anime])
    end
  end

  describe "この作品の曲が入っているアルバムの一覧" do
    def album(key, name)
      Album.create!(spotify_album_id: key.ljust(22, "0"), name:, image_url: "https://example.com/#{key}.jpg")
    end

    def add_anime_song(album, song_type: :soundtrack, target_anime: anime)
      create(:anime_song, anime: target_anime, song: create(:song, album:), song_type:)
    end

    def add_series_song(album, song_type: :soundtrack)
      create(:series_song, anime_series: series, song: create(:song, album:), song_type:)
    end

    def rest_links
      page.css("a[href]").select { |a| a.text.include?("残りを取り込む") }
    end

    def link_params(link)
      Rack::Utils.parse_nested_query(URI.parse(link["href"]).query)["album_import"]
    end

    def rest_link(album)
      rest_links.find { |link| link_params(link)["spotify_album"] == album.spotify_album_id }
    end

    # 「残りを取り込む」を 1 つだけ含む一番外側の要素を、そのアルバムの行とみなす（行が 2 つ以上あるときに使う）
    def row(album)
      node = rest_link(album)
      node = node.parent while node.parent.element? && node.parent.css("a").count { |a| a.text.include?("残りを取り込む") } == 1
      node
    end

    it "この作品の曲とシリーズ共通の曲が入っているアルバムを、名前・画像・登録済みの曲数つきで並べる" do
      mixed = album("mixed", "青空の音楽集")
      common = album("common", "星空の音楽集")
      add_anime_song(mixed)
      add_anime_song(mixed)
      add_series_song(mixed)
      add_series_song(common)

      get edit_admin_anime_path(anime)

      expect(rest_links.size).to eq(2)
      expect(row(mixed).text).to include("青空の音楽集")
      expect(row(mixed).text).to match(/(?<!\d)3(?!\d)/)
      expect(row(mixed).css("img").map { |img| img["src"] }).to include(mixed.image_url)
      expect(row(common).text).to include("星空の音楽集")
      expect(row(common).text).to match(/(?<!\d)1(?!\d)/)
      expect(page.text).to include("ほかのアルバムに紐づいた曲は数えません")
    end

    it "同じ曲がこの作品とシリーズ共通の両方に紐づいていても、1 曲と数える" do
      both = album("both", "青空の音楽集")
      song = create(:song, album: both)
      create(:anime_song, anime:, song:, song_type: :soundtrack)
      create(:series_song, anime_series: series, song:, song_type: :soundtrack)
      other = album("other", "星空の音楽集")
      add_anime_song(other)

      get edit_admin_anime_path(anime)

      expect(row(both).text).to match(/(?<!\d)1(?!\d)/)
      expect(row(both).text).not_to match(/(?<!\d)2(?!\d)/)
    end

    it "同じシリーズの別の作品だけの曲と、無関係な作品の曲のアルバムは出さず、曲数にも数えない" do
      sibling = create(:anime, anime_series: series)
      own = album("own", "青空の音楽集")
      sibling_only = album("sibling", "別の期の音楽集")
      unrelated = album("unrelated", "無関係の音楽集")
      add_anime_song(own)
      add_anime_song(own, target_anime: sibling)
      add_anime_song(sibling_only, target_anime: sibling)
      add_anime_song(unrelated, target_anime: standalone)
      other = album("other", "星空の音楽集")
      add_anime_song(other)
      add_anime_song(other)

      get edit_admin_anime_path(anime)

      expect(rest_links.map { |link| link_params(link)["spotify_album"] })
        .to contain_exactly(own.spotify_album_id, other.spotify_album_id)
      expect(page.text).not_to include("別の期の音楽集")
      expect(page.text).not_to include("無関係の音楽集")
      expect(row(own).text).to match(/(?<!\d)1(?!\d)/)
    end

    it "シリーズの無い作品でも、この作品の曲のアルバムを並べる" do
      own = album("own", "青空の音楽集")
      add_anime_song(own, target_anime: standalone)

      get edit_admin_anime_path(standalone)

      expect(page.text).to include("青空の音楽集")
      expect(rest_link(own)).to be_present
    end

    it "「残りを取り込む」で、ID・帰属先・種別がフォームに入る。帰属先と種別は既存の曲で最も多いもの" do
      target = album("target", "青空の音楽集")
      add_series_song(target, song_type: :image)
      add_series_song(target, song_type: :image)
      add_anime_song(target, song_type: :soundtrack)

      get edit_admin_anime_path(anime)
      link = rest_link(target)

      expect(link["href"].split("?").first).to eq(edit_admin_anime_path(anime))
      expect(link_params(link)).to include("spotify_album" => target.spotify_album_id, "target" => "series", "song_type" => "image")

      get link["href"]

      expect(form_value("spotify_album")).to eq(target.spotify_album_id)
      expect(selected_value("target")).to eq("series")
      expect(selected_value("song_type")).to eq("image")
      # 初期値なので、ほかの値にも変えられる
      expect(select_options("target")).to eq(%w[anime series])
      expect(select_options("song_type")).to match_array(AnimeSong.song_types.keys)
    end

    it "同数なら、帰属先はこの作品、種別は enum の順で先のもの" do
      target = album("target", "青空の音楽集")
      add_series_song(target, song_type: :soundtrack)
      add_anime_song(target, song_type: :image)

      get edit_admin_anime_path(anime)

      expect(link_params(rest_link(target))).to include("target" => "anime", "song_type" => "image")
    end

    %i[op ed].each do |song_type|
      it "既存の曲が #{song_type.upcase} のときの種別の初期値は「その他」" do
        target = album("target", "青空の音楽集")
        add_anime_song(target, song_type:)

        get edit_admin_anime_path(anime)
        link = rest_link(target)
        expect(link_params(link)).to include("song_type" => "other")

        get link["href"]
        expect(selected_value("song_type")).to eq("other")
      end
    end

    it "作品の更新に失敗しても、フォームと一覧つきで編集画面が出る" do
      target = album("target", "青空の音楽集")
      add_anime_song(target)

      patch admin_anime_path(anime), params: { anime: { title: "" } }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(import_form).to be_present
      expect(page.text).to include("青空の音楽集")
      expect(rest_link(target)).to be_present
    end
  end
end
