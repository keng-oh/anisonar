require 'rails_helper'

# 管理画面のメニューとダッシュボードの確認待ち (#232)
RSpec.describe "管理画面のメニューとダッシュボード", type: :request do
  before { sign_in create(:user, :admin) }

  # メニューのリンク先を、直前の見出しごとにまとめる
  def menu_groups(titles)
    current = nil
    sidebar.xpath(".//*").each_with_object(Hash.new { |h, k| h[k] = [] }) do |node, groups|
      if node.name == "a"
        groups[current] << node["href"] if current
      elsif node.at_css("a").nil? && titles.include?(node.text.strip)
        current = node.text.strip
      end
    end
  end

  describe "メニュー" do
    before { get admin_root_path }

    it "確認・データ・取得と連携の 3 つに分かれる" do
      groups = menu_groups([ "確認", "データ", "取得と連携" ])

      expect(groups.keys).to eq([ "確認", "データ", "取得と連携" ])
      expect(groups["確認"]).to include(admin_review_tasks_path, admin_data_checks_path, admin_attribution_decisions_path)
      expect(groups["データ"]).to include(admin_animes_path, all_admin_songs_path, admin_artists_path)
      expect(groups["取得と連携"]).to include(cover_images_admin_integrations_path, crawl_requests_admin_integrations_path,
                                              annict_sync_admin_integrations_path)
    end

    it "付け替えの履歴へメニューから行ける" do
      link = sidebar.css("a[href]").find { |a| a["href"] == admin_attribution_decisions_path }

      expect(link&.text).to include("付け替えの履歴")

      get link["href"]
      expect(response).to have_http_status(:ok)
    end

    it "「楽曲追加」「アーティスト追加」はメニューに無い" do
      hrefs = sidebar.css("a[href]").map { |a| a["href"] }

      expect(hrefs).not_to include(new_admin_song_path, new_admin_artist_path)
    end
  end

  it "楽曲の一覧に楽曲を追加するリンクがある" do
    get all_admin_songs_path

    expect(page_main.css("a[href^='#{new_admin_song_path}']")).not_to be_empty
  end

  it "アーティストの一覧にアーティストを追加するリンクがある" do
    get admin_artists_path

    expect(page_main.css("a[href^='#{new_admin_artist_path}']")).not_to be_empty
  end

  describe "ダッシュボードの確認待ち" do
    # href がどれかの接頭辞に当たるリンクの中の数字
    def linked_counts(*prefixes)
      page_main.css("a[href]").select { |a| prefixes.any? { |prefix| a["href"].start_with?(prefix) } }
               .flat_map { |a| a.text.scan(/\d+/) }
    end

    let(:series) { create(:anime_series) }

    before do
      # 要確認: アーティスト 2 件 + 曲の付け替え 1 件
      2.times { |i| create_artist_review(name: "歌手#{%w[あ い][i]}") }
      create_reattach_review(title: "要確認の歌", series:)

      # 点検で見つかったもの: 最新の点検の 5 件（前の点検の結果は数えない）
      [ [ 2.days.ago, 9 ], [ 1.day.ago, 5 ] ].each do |started_at, count|
        run = create(:data_check_run, started_at:, finished_at: started_at)
        result = run.results.create!(check_key: DataChecks::NoisySongTitles::KEY, findings_count: count)
        count.times { result.findings.create!(label: "混入物のある曲") }
      end

      # クロールの失敗: 4 件
      create_list(:crawl_request, 4, status: :failed)
      create(:crawl_request, status: :done)
    end

    it "一番上に「確認待ち」を置く" do
      get admin_root_path

      text = page_main.text
      expect(text).to include("確認待ち")
      [ "今週の新規登録", "最近追加された楽曲" ].each do |later|
        expect(text.index("確認待ち")).to be < text.index(later) if text.include?(later)
      end
    end

    it "要確認の件数から見直しへ移れる" do
      get admin_root_path

      expect(linked_counts(admin_review_tasks_path)).to include("3")
    end

    it "点検で見つかったものの件数から、データの点検へ移れる" do
      get admin_root_path

      expect(linked_counts(admin_data_checks_path)).to include("5")
    end

    it "クロールの失敗の件数から、クロールの画面へ移れる" do
      get admin_root_path

      expect(linked_counts(crawl_requests_admin_integrations_path,
                           admin_data_check_path(DataChecks::CrawlFailures::KEY))).to include("4")
    end
  end

  it "確認するものも点検の結果も無くても、ダッシュボードを開ける" do
    get admin_root_path

    expect(response).to have_http_status(:ok)
    expect(page_main.text).to include("確認待ち")
  end

  # 見た目の確認はできないので、幅が狭いときにメニューを開く操作と、表の横スクロールがあることだけを確かめる
  describe "スマホの幅" do
    let(:series) { create(:anime_series) }

    before do
      create_artist_review(name: "確認待ちの歌手")
      create_reattach_review(title: "要確認の歌", series:)
    end

    def expect_usable_on_narrow_screen
      page = response.parsed_body
      expect(page.at_css("meta[name=viewport]")["content"]).to include("width=device-width")
      toggle = page.at_css("input.drawer-toggle")
      expect(toggle).to be_present
      expect(page.css("label[for='#{toggle['id']}']").size).to be >= 2 # 開くと閉じる
      page.css("main table").each do |table|
        expect(table.ancestors.any? { |a| a["class"].to_s.split.include?("overflow-x-auto") }).to be(true)
      end
    end

    it "見直しの 2 つの一覧でメニューを開け、表は横にスクロールできる" do
      get admin_review_tasks_path
      expect_usable_on_narrow_screen

      open_reattach_tab
      expect(page_main.text).to include("要確認の歌")
      expect_usable_on_narrow_screen
    end
  end
end
