require 'rails_helper'

# 見直しの画面で、アーティストと曲の付け替えの要確認を処理する (#232)
RSpec.describe "管理画面の見直し（曲の付け替え）", type: :request do
  let!(:ai_bot) { create(:user, email: User::AI_USER_EMAIL, role: :ai) }
  let(:admin) { create(:user, :admin) }
  let(:series) { create(:anime_series, name: "迷宮シリーズ") }
  let(:crawled_at) { Time.zone.local(2026, 4, 1) }
  let!(:first_anime) { create(:anime, anime_series: series, title: "迷宮の一期", season: "2024-spring", created_at: crawled_at - 1.day) }
  let!(:second_anime) { create(:anime, anime_series: series, title: "迷宮の二期", season: "2025-spring", created_at: crawled_at - 1.day) }
  let!(:series_review) { create_reattach_review(title: "シリーズ直付けの歌", series:, reason: "どの期か分からない") }
  let!(:anime_review) { create_reattach_review(title: "一期に偏った歌", series:, from_anime: first_anime, reason: "資料に記載が無い") }

  before do
    create(:crawl_request, :for_series, anime_series: series, status: :done, updated_at: crawled_at)
    sign_in admin
  end

  def candidates = DataChecks::SeriesAttribution.call.map(&:record)

  def expect_listed(*reviews)
    reviews.each { |review| expect(fix_link(review[:song])).to be_present, "「#{review[:song].title}」が一覧に無い" }
  end

  def expect_not_listed(*reviews)
    reviews.each do |review|
      expect(page_main.text).not_to include(review[:song].title)
      expect(fix_link(review[:song])).to be_nil
    end
  end

  # 「曲を直す」で開く編集画面から、紐づけを置き換えて保存する
  def fix_song(review, anime_entries: [], series_entries: [])
    open_reattach_tab
    get fix_link(review[:song])["href"]
    expect(response).to have_http_status(:ok)
    return_to = response.parsed_body.at_css("input[name=return_to]")&.[]("value")

    song = review[:song]
    indexed = ->(entries) { entries.each_with_index.to_h { |entry, i| [ i.to_s, entry ] } }
    patch admin_song_path(song), params: {
      song: { title: song.title, artist_id: song.artist_id,
              anime_entries: indexed.call(anime_entries), series_entries: indexed.call(series_entries) },
      return_to:
    }.compact
    expect(response).to have_http_status(:redirect)
    follow_redirect!
  end

  describe "タブと一覧" do
    it "「アーティスト」と「曲の付け替え」のタブがある" do
      get admin_review_tasks_path

      labels = page_main.css("a, button, [role=tab], input[type=radio]").map { |n| "#{n.text} #{n['aria-label']}" }
      expect(labels).to include(a_string_matching(/\A\s*アーティスト(?!の)/), a_string_matching(/曲の付け替え(?!の履歴)/))
    end

    it "アーティストの要確認が見直しに出る" do
      task = create_artist_review(name: "確認待ちの歌手")

      get admin_review_tasks_path

      expect(page_main.text).to include("確認待ちの歌手")
      expect(page_main.css("a[href]").map { |a| a["href"] }).to include(admin_review_task_path(task))
    end

    it "曲の付け替えの要確認が、理由と今の紐づけ先と「曲を直す」「今のままでよい」付きで出る" do
      open_reattach_tab

      expect(page_main.text).to include("シリーズ直付けの歌", "一期に偏った歌", "どの期か分からない", "資料に記載が無い",
                                        "迷宮シリーズ", "迷宮の一期")
      expect_listed(series_review, anime_review)
      [ series_review, anime_review ].each { |review| expect(keep_form(review[:song])[:path]).to be_present }
    end

    it "判断待ち・付け替え済み・今のままの曲は出さない" do
      request = create(:attribution_request, anime_series: series)
      others = { pending: "判断待ちの歌", moved: "付け替え済みの歌", kept: "確定した歌" }.map do |result, title|
        link = create(:series_song, anime_series: series, song: create(:song, title:))
        create(:attribution_decision, attribution_request: request, song: link.song, result:)
        { song: link.song }
      end

      open_reattach_tab

      expect_listed(series_review, anime_review)
      expect_not_listed(*others)
    end

    it "元の紐づけがもう残っていない曲は、点検を待たずに出さない" do
      series_review[:link].destroy!

      open_reattach_tab

      expect_not_listed(series_review)
      expect_listed(anime_review)

      anime_review[:link].update!(anime: second_anime)
      open_reattach_tab

      expect_not_listed(series_review, anime_review)
    end

    it "一般ユーザーは「今のままでよい」を実行できない" do
      open_reattach_tab
      form = keep_form(series_review[:song])
      sign_out admin
      sign_in create(:user)

      submit(form)

      expect(response).to redirect_to(root_path)
      expect(series_review[:decision].reload).to be_needs_review
    end
  end

  describe "今のままでよい" do
    it "押した曲だけがすぐに一覧から消え、紐づけは変わらない" do
      press_keep(series_review[:song])
      open_reattach_tab

      expect_not_listed(series_review)
      expect_listed(anime_review)
      expect(SeriesSong.find_by(id: series_review[:link].id)).to have_attributes(song_id: series_review[:song].id, song_type: "op")
    end

    it "押した後は、残りの付け替えの要確認が並ぶ一覧に戻る" do
      open_reattach_tab
      submit(keep_form(series_review[:song]))
      expect(response).to have_http_status(:redirect)
      follow_redirect!

      # 戻り先の URL は決めない。移った先で続けて処理できることを確かめる（通知には曲名が出てもよい）
      expect_listed(anime_review)
      expect(fix_link(series_review[:song])).to be_nil
    end

    it "同じ曲の要確認が 2 件（シリーズ直付けと 1 作品）あっても、一度押せば一覧から消える" do
      song = series_review[:song]
      create(:anime_song, anime: first_anime, song:)
      create(:attribution_decision, attribution_request: series_review[:decision].attribution_request, song:,
                                    from_anime: first_anime, result: :needs_review, decided_at: Time.current)

      press_keep(song)
      open_reattach_tab

      expect_not_listed(series_review)
      expect_listed(anime_review)
      get admin_root_path
      expect(menu_review_counts).to eq([ "1" ])
    end

    it "シリーズに直接紐づいた曲は、点検の候補に戻らない" do
      expect(candidates).to include(series_review[:link])

      press_keep(series_review[:song])

      expect(candidates).not_to include(series_review[:link])
    end

    it "1 つの作品に紐づいた曲も、点検の候補に戻らない" do
      expect(candidates).to include(anime_review[:link])

      press_keep(anime_review[:song])

      expect(candidates).not_to include(anime_review[:link])
    end

    it "自動の付け替えの依頼に戻らない" do
      press_keep(series_review[:song])
      press_keep(anime_review[:song])
      run = create(:data_check_run)
      result = run.results.create!(check_key: DataChecks::SeriesAttribution::KEY, findings_count: 2)
      [ series_review, anime_review ].each { |review| result.findings.create!(record: review[:link], label: review[:song].title) }

      expect { Attributions::EnqueueService.call(run) }.not_to change(AttributionDecision, :count)
    end
  end

  describe "曲を直す" do
    it "シリーズの紐づけを作品に直すと、すぐに一覧から消える" do
      fix_song(series_review, anime_entries: [ { anime_id: second_anime.id, song_type: "op" } ])
      open_reattach_tab

      expect(series_review[:song].reload.series_songs).to be_empty
      expect_not_listed(series_review)
      expect_listed(anime_review)
    end

    it "作品の紐づけを別の作品に直すと、すぐに一覧から消える" do
      fix_song(anime_review, anime_entries: [ { anime_id: second_anime.id, song_type: "op" } ])
      open_reattach_tab

      expect_not_listed(anime_review)
      expect_listed(series_review)
    end

    it "元の紐づけを残したまま保存した曲は、一覧に残る" do
      fix_song(anime_review, anime_entries: [ { anime_id: first_anime.id, song_type: "op" },
                                              { anime_id: second_anime.id, song_type: "ed" } ])
      open_reattach_tab

      expect_listed(anime_review)
    end
  end

  describe "メニューの件数" do
    before { create_artist_review(name: "確認待ちの歌手") }

    it "アーティストと曲の付け替えの要確認の合計が出る" do
      get admin_root_path

      expect(menu_review_counts).to eq([ "3" ])
    end

    it "「今のままでよい」を押すと減る" do
      press_keep(series_review[:song])
      get admin_root_path

      expect(menu_review_counts).to eq([ "2" ])
    end

    it "元の紐づけを直した曲は数えない" do
      series_review[:link].destroy!

      get admin_root_path

      expect(menu_review_counts).to eq([ "2" ])
    end

    it "曲の付け替えの要確認だけでも出る" do
      ReviewTask.delete_all

      get admin_root_path

      expect(menu_review_counts).to eq([ "2" ])
    end

    it "確認待ちが無ければ数字を出さない" do
      ReviewTask.delete_all
      [ series_review, anime_review ].each { |review| review[:link].destroy! }

      get admin_root_path

      expect(menu_review_counts).to be_empty
    end
  end
end
