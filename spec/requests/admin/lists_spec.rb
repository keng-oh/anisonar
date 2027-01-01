require 'rails_helper'

RSpec.describe "管理画面の一覧", type: :request do
  let(:admin) { create(:user, :admin) }

  before { sign_in admin }

  describe "楽曲一覧" do
    let!(:op_song) { create(:anime_song, song_type: :op, anime: create(:anime, title: "星空ロケット", watchers_count: 5)).song }
    let!(:ed_song) { create(:anime_song, song_type: :ed, anime: create(:anime, title: "海辺の物語", watchers_count: 50)).song }
    let!(:series_song) { create(:series_song, song_type: :insert, anime_series: create(:anime_series, name: "魔法シリーズ")).song }

    it "種別で絞り込める" do
      get all_admin_songs_path(song_type: "ed")
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(ed_song.title)
      expect(response.body).not_to include(op_song.title)
    end

    it "アニメ名で絞り込める" do
      get all_admin_songs_path(anime_q: "星空")
      expect(response.body).to include(op_song.title)
      expect(response.body).not_to include(ed_song.title)
    end

    it "アニメの人気順で並べ替えられる" do
      get all_admin_songs_path(sort: "anime_popularity")
      expect(response).to have_http_status(:ok)
      expect(response.body.index(ed_song.title)).to be < response.body.index(op_song.title)
    end

    it "シリーズへの紐づけも表示される" do
      get all_admin_songs_path
      expect(response.body).to include("魔法シリーズ（シリーズ）")
    end

    it "許可リスト外の値でもエラーにならない" do
      get all_admin_songs_path(song_type: "x'; DROP TABLE songs;--", sort: "bogus")
      expect(response).to have_http_status(:ok)
    end

    it "編集リンクに戻り先が付く" do
      get all_admin_songs_path(song_type: "ed")
      expect(response.body).to include(CGI.escape("/admin/songs/all?song_type=ed"))
    end
  end

  describe "アーティスト一覧" do
    let!(:person) { create(:artist, name: "個人さん", artist_type: :person) }
    let!(:unit) { create(:artist, name: "ユニットさん", artist_type: :unit) }

    it "種別で絞り込める" do
      get admin_artists_path(artist_type: "unit")
      expect(response.body).to include("ユニットさん")
      expect(response.body).not_to include("個人さん")
    end

    it "曲数の多い順で並べ替えられる" do
      create_list(:song, 2, artist: unit)
      get admin_artists_path(sort: "songs_count")
      expect(response).to have_http_status(:ok)
      expect(response.body.index("ユニットさん")).to be < response.body.index("個人さん")
    end

    it "許可リスト外の種別でもエラーにならない" do
      get admin_artists_path(artist_type: "bogus")
      expect(response).to have_http_status(:ok)
    end
  end

  describe "クロール依頼の一覧" do
    let!(:star) { create(:crawl_request, anime: create(:anime, title: "星空ロケット"), status: :failed) }
    let!(:sea) { create(:crawl_request, anime: create(:anime, title: "海辺の物語"), status: :failed) }
    let!(:done) { create(:crawl_request, anime: create(:anime, title: "星空済み"), status: :done) }

    it "作品名と状態を組み合わせて絞り込める" do
      get crawl_requests_admin_integrations_path(status: "failed", q: "星空")
      expect(response.body).to include("星空ロケット")
      expect(response.body).not_to include("海辺の物語")
      expect(response.body).not_to include("星空済み")
    end

    it "やり直し・削除の後も状態・検索語・日付・ページが保たれる" do
      kept = { status: "failed", q: "星空", crawled_before: "2026-05-01", page: "2" }
      post retry_admin_crawl_request_path(star, kept)
      expect(response).to redirect_to(crawl_requests_admin_integrations_path(kept))

      delete admin_crawl_request_path(sea, status: "failed", q: "海辺", crawled_before: "2026-05-01")
      expect(response).to redirect_to(crawl_requests_admin_integrations_path(status: "failed", q: "海辺", crawled_before: "2026-05-01"))
    end
  end

  describe "クロール依頼の日付の絞り込みと並び順" do
    def jst(*args) = Time.find_zone!("Asia/Tokyo").local(*args)

    def request_for(title, status:, watchers: 0, updated_at: jst(2026, 1, 1), season: "2000-spring", **attrs)
      anime = create(:anime, title: title, watchers_count: watchers, season: season)
      create(:crawl_request, anime: anime, status: status, updated_at: updated_at, **attrs)
    end

    def rows = Nokogiri::HTML(response.body).css("table tbody tr")

    def row(title) = rows.find { |tr| tr.text.include?(title) }

    # 画面に出ている順の作品名
    def listed(*titles)
      rows.filter_map { |tr| titles.find { |t| tr.text.include?(t) } }
    end

    let(:titles) { %w[古い完了 古い失敗 境界の完了 新しい完了 古い処理待ち 古いクロール中] }

    describe "日付" do
      before do
        request_for("古い完了", status: :done, updated_at: jst(2026, 4, 30, 23, 59, 59))
        request_for("古い失敗", status: :failed, updated_at: jst(2026, 3, 1))
        request_for("境界の完了", status: :done, updated_at: jst(2026, 5, 1))
        request_for("新しい完了", status: :done, updated_at: jst(2026, 6, 1))
        request_for("古い処理待ち", status: :pending, updated_at: jst(2026, 1, 1))
        request_for("古いクロール中", status: :crawling, updated_at: jst(2026, 1, 1))
      end

      def filtered(**params)
        get crawl_requests_admin_integrations_path(params)
        expect(response).to have_http_status(:ok)
        listed(*titles)
      end

      it "完了は指定日の 0:00 JST より前だけを出す" do
        expect(filtered(status: "done", crawled_before: "2026-05-01")).to contain_exactly("古い完了")
      end

      it "失敗も絞り込める" do
        expect(filtered(status: "failed", crawled_before: "2026-05-01")).to contain_exactly("古い失敗")
        expect(filtered(status: "failed", crawled_before: "2026-03-01")).to be_empty
      end

      it "「全て」では処理待ち・クロール中を混ぜない" do
        expect(filtered(status: "all", crawled_before: "2026-05-01")).to contain_exactly("古い完了", "古い失敗")
      end

      it "作品名の絞り込みと併用できる" do
        expect(filtered(status: "all", crawled_before: "2026-05-01", q: "失敗")).to contain_exactly("古い失敗")
      end

      it "処理待ち・クロール中を選んだときは日付を無視する" do
        expect(filtered(status: "pending", crawled_before: "2000-01-01")).to contain_exactly("古い処理待ち")
        expect(filtered(status: "crawling", crawled_before: "2000-01-01")).to contain_exactly("古いクロール中")
        expect(filtered(crawled_before: "2000-01-01")).to contain_exactly("古い処理待ち")
      end

      it "解釈できない日付は無視する" do
        [ "abc", "2026-13-45", "2026-02-30" ].each do |value|
          expect(filtered(status: "done", crawled_before: value))
            .to contain_exactly("古い完了", "境界の完了", "新しい完了"), "crawled_before=#{value}"
        end
      end

      it "日付が文字列でない形で届いても無視する" do
        [ { a: "2026-05-01" }, [ "2026-05-01" ] ].each do |value|
          expect(filtered(status: "done", crawled_before: value))
            .to contain_exactly("古い完了", "境界の完了", "新しい完了"), "crawled_before=#{value}"
        end
      end

      it "指定した日付が入力欄に残る" do
        filtered(status: "done", crawled_before: "2026-05-01")
        form = Nokogiri::HTML(response.body).css("form").find { |f| f["method"] == "get" && f.at_css("[name=status]") }
        expect(form.at_css("[name=crawled_before]")&.[]("value")).to eq("2026-05-01")
      end

      it "ページ送りのリンクが日付を引き継ぐ" do
        20.times { |i| request_for("追加#{i}", status: :done) }
        get crawl_requests_admin_integrations_path(status: "done", crawled_before: "2026-05-01")

        hrefs = Nokogiri::HTML(response.body).css("a").filter_map { |a| a["href"] }.grep(/page=2/)
        expect(hrefs).not_to be_empty
        expect(hrefs).to all(include("crawled_before=2026-05-01"))
      end
    end

    describe "並び順" do
      let(:order_titles) { %w[人気大 人気中 人気小] }

      def create_requests(status)
        request_for("人気小", status: status, watchers: 1, updated_at: jst(2026, 1, 1), created_at: jst(2025, 1, 3))
        request_for("人気大", status: status, watchers: 1000, updated_at: jst(2026, 1, 3), created_at: jst(2025, 1, 1))
        request_for("人気中", status: status, watchers: 100, updated_at: jst(2026, 1, 2), created_at: jst(2025, 1, 2))
      end

      %w[done failed].each do |status|
        it "#{status} は視聴者数の多い順" do
          create_requests(status)
          get crawl_requests_admin_integrations_path(status: status)

          expect(listed(*order_titles)).to eq %w[人気大 人気中 人気小]
        end
      end

      { "pending" => "pending", "crawling" => "crawling", "all" => "done" }.each do |selected, status|
        it "#{selected} は更新日時の古い順" do
          create_requests(status)
          get crawl_requests_admin_integrations_path(status: selected)

          expect(listed(*order_titles)).to eq %w[人気小 人気中 人気大]
        end
      end

      it "1 ページ目は視聴者数の上位から出る" do
        20.times { |i| request_for("その他#{i}", status: :done, watchers: 10) }
        request_for("最後に作った人気作", status: :done, watchers: 5000)
        get crawl_requests_admin_integrations_path(status: "done")

        expect(rows.first.text).to include("最後に作った人気作")
      end
    end

    describe "表示" do
      let(:crawled) { jst(2025, 3, 4, 5, 6) }
      let(:crawled_text) { %r{2025[-/年]0?3[-/月]0?4日?\s*0?5[:時]06} }

      it "完了・失敗の行に、最後にクロールした日時と視聴者数が出る" do
        request_for("完了作", status: :done, watchers: 12345, updated_at: crawled, created_at: jst(2024, 1, 1))
        request_for("失敗作", status: :failed, watchers: 6789, updated_at: crawled, created_at: jst(2024, 1, 1))
        get crawl_requests_admin_integrations_path(status: "all")

        expect(row("完了作").text).to match(crawled_text).and match(/12,?345/)
        expect(row("失敗作").text).to match(crawled_text).and match(/6,?789/)
      end

      it "シリーズの視聴者数は所属作品の最大値" do
        series = create(:anime_series, name: "長寿シリーズ")
        create(:anime, anime_series: series, watchers_count: 1111)
        create(:anime, anime_series: series, watchers_count: 4321)
        create(:crawl_request, :for_series, anime_series: series, status: :done)
        get crawl_requests_admin_integrations_path(status: "done")

        expect(row("長寿シリーズ").text).to match(/4,?321/)
        expect(row("長寿シリーズ").text).not_to match(/1,?111|5,?432/)
      end

      it "処理待ち・クロール中の行の最後にクロールした日時は「-」" do
        request_for("待ち作", status: :pending, updated_at: crawled, created_at: jst(2024, 1, 1))
        request_for("処理中作", status: :crawling, updated_at: crawled, created_at: jst(2024, 1, 1))
        get crawl_requests_admin_integrations_path(status: "all")

        %w[待ち作 処理中作].each do |title|
          expect(row(title).css("td").map { |td| td.text.strip }).to include("-")
          expect(row(title).text).not_to match(crawled_text)
        end
      end
    end

    describe "クエリ数" do
      def count_queries
        count = 0
        callback = ->(*, payload) { count += 1 unless payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name]) }
        # テスト全体が 1 つの executor で動き、クエリキャッシュがリクエストをまたいで残るため、数える前に空にする
        ActiveRecord::Base.connection_pool.clear_query_cache
        ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
        count
      end

      def add_requests(number, status)
        number.times do
          create(:crawl_request, anime: create(:anime), status: status)
          series = create(:anime_series)
          create_list(:anime, 2, anime_series: series)
          create(:crawl_request, :for_series, anime_series: series, status: status)
        end
      end

      %w[pending done all].each do |status|
        it "#{status} の一覧は、件数が増えてもクエリ数が増えない" do
          record = status == "all" ? :done : status.to_sym
          add_requests(2, record)
          get crawl_requests_admin_integrations_path(status: status)
          few = count_queries { get crawl_requests_admin_integrations_path(status: status) }

          add_requests(6, record)
          many = count_queries { get crawl_requests_admin_integrations_path(status: status) }

          expect(response).to have_http_status(:ok)
          expect(many).to eq(few)
        end
      end
    end
  end

  describe "アニメ一覧の一括クロール依頼" do
    let!(:aired) { create(:anime, title: "放送済み", season: "2000-spring", watchers_count: 1) }
    let!(:no_season) { create(:anime, title: "季節なし", season: nil, watchers_count: 1) }
    let!(:unaired) { create(:anime, title: "放送前", season: "#{Date.current.year + 1}-winter", watchers_count: 9999) }

    it "絞り込み結果の依頼は放送前の作品を除く" do
      post bulk_enqueue_crawl_requests_admin_animes_path, params: { scope: "filtered" }

      expect(CrawlRequest.all.map(&:anime)).to contain_exactly(aired, no_season)
    end

    it "放送前の作品は、上限の 50 件の枠を使わない" do
      create_list(:anime, 50, season: "#{Date.current.year + 1}-winter", watchers_count: 5000)

      post bulk_enqueue_crawl_requests_admin_animes_path, params: { scope: "filtered" }

      expect(CrawlRequest.all.map(&:anime)).to contain_exactly(aired, no_season)
    end

    it "選んだアニメの依頼では、放送前の作品も追加する" do
      post bulk_enqueue_crawl_requests_admin_animes_path, params: { scope: "selected", anime_ids: [ unaired.id ] }

      expect(CrawlRequest.all.map(&:anime)).to eq [ unaired ]
    end

    it "確認の文に放送前を除くことを書く" do
      get admin_animes_path

      button = Nokogiri::HTML(response.body).at_css("[name=scope][value=filtered]")
      expect(button["data-turbo-confirm"]).to include("放送前")
    end
  end
end
