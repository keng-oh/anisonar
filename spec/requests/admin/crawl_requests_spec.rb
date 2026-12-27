require 'rails_helper'

RSpec.describe "Admin::CrawlRequests", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:future_season) { "#{Date.current.year + 1}-winter" }

  before { sign_in admin }

  def jst(*args) = Time.find_zone!("Asia/Tokyo").local(*args)

  def request_for(status:, title: nil, watchers: 0, season: "2000-spring", updated_at: jst(2026, 1, 1), **attrs)
    anime = create(:anime, { watchers_count: watchers, season: season }.merge({ title: title }.compact))
    create(:crawl_request, anime: anime, status: status, updated_at: updated_at, **attrs)
  end

  def statuses(*requests) = requests.map { |r| r.reload.status }

  def queue_path = crawl_requests_admin_integrations_path

  def redirect_params
    Rack::Utils.parse_query(URI(response.location).query).reject { |_, v| v.blank? }
  end

  describe "POST bulk_retry（scope=selected）" do
    def retry_selected(*ids, **params)
      post bulk_retry_admin_crawl_requests_path, params: { scope: "selected", crawl_request_ids: ids, **params }
    end

    it "選んだ完了・失敗の依頼だけを処理待ちに戻す" do
      done = request_for(status: :done)
      failed = request_for(status: :failed, error_message: "timeout")
      other = request_for(status: :done)

      retry_selected(done.id, failed.id)

      expect(statuses(done, failed, other)).to eq %w[pending pending done]
      expect(failed.error_message).to be_nil
      expect(flash[:notice]).to start_with("2 件を処理待ちに戻しました")
      expect(URI(response.location).path).to eq(queue_path)
    end

    it "処理待ち・クロール中は対象にしない" do
      pending = request_for(status: :pending)
      crawling = request_for(status: :crawling)

      retry_selected(pending.id, crawling.id)

      expect(statuses(pending, crawling)).to eq %w[pending crawling]
      expect(pending.updated_at).to eq jst(2026, 1, 1)
      expect(crawling.updated_at).to eq jst(2026, 1, 1)
      expect(flash[:notice]).to start_with("0 件を処理待ちに戻しました")
    end

    it "視聴者数の多い順に処理待ちに並ぶ" do
      low = request_for(status: :done, watchers: 1)
      high = request_for(status: :done, watchers: 100)

      retry_selected(low.id, high.id)

      expect(CrawlRequest.pending.order(:updated_at, :id).to_a).to eq [ high, low ]
    end

    it "選んだ放送前の作品も戻す" do
      unaired = request_for(status: :failed, season: future_season)

      retry_selected(unaired.id)

      expect(statuses(unaired)).to eq %w[pending]
    end

    it "存在しない id は無視する" do
      done = request_for(status: :done)

      retry_selected(done.id, 0, "abc")

      expect(response).to have_http_status(:found)
      expect(statuses(done)).to eq %w[pending]
      expect(flash[:notice]).to start_with("1 件を処理待ちに戻しました")
    end

    it "何も選んでいなければ、警告を出して戻る" do
      done = request_for(status: :done)

      post bulk_retry_admin_crawl_requests_path, params: { scope: "selected", status: "done" }

      expect(response).to have_http_status(:found)
      expect(URI(response.location).path).to eq(queue_path)
      expect(flash[:alert]).to be_present
      expect(statuses(done)).to eq %w[done]
    end

    it "状態・検索語・日付を保ち、ページは外して戻る" do
      done = request_for(status: :done, title: "星空")

      retry_selected(done.id, status: "done", q: "星空", crawled_before: "2026-05-01", page: "3")

      expect(URI(response.location).path).to eq(queue_path)
      expect(redirect_params).to eq("status" => "done", "q" => "星空", "crawled_before" => "2026-05-01")
    end
  end

  describe "POST bulk_retry（scope=filtered）" do
    def retry_filtered(**params)
      post bulk_retry_admin_crawl_requests_path, params: { scope: "filtered", **params }
    end

    it "状態で絞り込んだ依頼を戻す" do
      done = request_for(status: :done)
      failed = request_for(status: :failed)

      retry_filtered(status: "failed")

      expect(statuses(done, failed)).to eq %w[done pending]
      expect(flash[:notice]).to start_with("1 件を処理待ちに戻しました")
    end

    it "作品名と日付の絞り込みを併用する（指定日の 0:00 JST ちょうどは含まない）" do
      hit = request_for(status: :done, title: "星空A", updated_at: jst(2026, 4, 30, 23, 59, 59))
      boundary = request_for(status: :done, title: "星空B", updated_at: jst(2026, 5, 1))
      other = request_for(status: :done, title: "海辺", updated_at: jst(2026, 1, 1))

      retry_filtered(status: "done", q: "星空", crawled_before: "2026-05-01", page: "2")

      expect(statuses(hit, boundary, other)).to eq %w[pending done done]
      expect(redirect_params).to eq("status" => "done", "q" => "星空", "crawled_before" => "2026-05-01")
    end

    it "「全て」では完了・失敗だけを戻し、処理待ち・クロール中は触らない" do
      done = request_for(status: :done)
      failed = request_for(status: :failed)
      pending = request_for(status: :pending, watchers: 1000)
      crawling = request_for(status: :crawling, watchers: 1000)

      retry_filtered(status: "all")

      expect(statuses(done, failed, pending, crawling)).to eq %w[pending pending pending crawling]
      expect(pending.updated_at).to eq jst(2026, 1, 1)
      expect(flash[:notice]).to start_with("2 件を処理待ちに戻しました")
    end

    it "対象の作品がすべて放送前の依頼は除く" do
      unaired = request_for(status: :done, season: future_season)
      series = create(:anime_series)
      create(:anime, anime_series: series, season: future_season)
      unaired_series = create(:crawl_request, :for_series, anime_series: series, status: :failed)
      mixed = create(:anime_series)
      create(:anime, anime_series: mixed, season: future_season)
      create(:anime, anime_series: mixed, season: "2000-spring")
      mixed_series = create(:crawl_request, :for_series, anime_series: mixed, status: :done)
      no_season = request_for(status: :done, season: nil)

      retry_filtered(status: "all")

      expect(statuses(unaired, unaired_series, mixed_series, no_season)).to eq %w[done failed pending pending]
    end

    it "視聴者数の多い順に 50 件まで戻す（放送前と処理待ちは枠を使わない）" do
      targets = (1..51).map { |i| request_for(status: i.odd? ? :done : :failed, watchers: i) }
      request_for(status: :done, watchers: 9999, season: future_season)
      request_for(status: :pending, watchers: 9999)

      retry_filtered(status: "all")

      expect(flash[:notice]).to start_with("50 件を処理待ちに戻しました")
      expect(targets.first.reload).to be_done
      retried = targets.drop(1).reverse
      expect(CrawlRequest.where(id: retried.map(&:id)).order(:updated_at, :id).to_a).to eq retried
      expect(retried.map { |r| r.reload.status }.uniq).to eq %w[pending]
    end

    it "対象が無ければ 0 件と通知する" do
      retry_filtered(status: "done")

      expect(response).to have_http_status(:found)
      expect(flash[:notice]).to start_with("0 件を処理待ちに戻しました")
    end

    it "不正な日付は無視してエラーにしない" do
      done = request_for(status: :done)

      retry_filtered(status: "done", crawled_before: "2026-13-45")

      expect(response).to have_http_status(:found)
      expect(statuses(done)).to eq %w[pending]
    end
  end

  describe "1 件のやり直し" do
    it "完了した依頼もやり直せる" do
      done = request_for(status: :done)

      post retry_admin_crawl_request_path(done)

      expect(done.reload).to be_pending
      expect(done.updated_at).to be > 1.minute.ago
    end

    it "失敗した依頼はエラーを消して処理待ちに戻す" do
      failed = request_for(status: :failed, error_message: "timeout")

      post retry_admin_crawl_request_path(failed)

      expect(failed.reload).to have_attributes(status: "pending", error_message: nil)
    end

    it "処理待ち・クロール中の依頼は変えない" do
      pending = request_for(status: :pending)
      crawling = request_for(status: :crawling)

      post retry_admin_crawl_request_path(pending)
      post retry_admin_crawl_request_path(crawling)

      expect(statuses(pending, crawling)).to eq %w[pending crawling]
      expect(pending.updated_at).to eq jst(2026, 1, 1)
    end

    it "存在しない id は 404" do
      post retry_admin_crawl_request_path(0)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "画面の操作" do
    let!(:done) { request_for(status: :done, title: "完了作") }
    let!(:failed) { request_for(status: :failed, title: "失敗作") }
    let!(:pending) { request_for(status: :pending, title: "待ち作") }
    let!(:crawling) { request_for(status: :crawling, title: "処理中作") }

    def page = Nokogiri::HTML(response.body)

    def bulk_form
      page.css("form").find { |f| URI(f["action"]).path == bulk_retry_admin_crawl_requests_path }
    end

    # フォームの中か、form 属性でフォームに紐づく要素
    def bulk_fields(selector)
      form = bulk_form
      return [] unless form

      outside = form["id"] ? page.css(selector).select { |e| e["form"] == form["id"] } : []
      (form.css(selector).to_a + outside).uniq(&:path)
    end

    def checkbox_ids
      page.css('input[type=checkbox][name="crawl_request_ids[]"]').map { |c| c["value"].to_i }
    end

    def retry_paths
      page.css("form").map { |f| URI(f["action"]).path }.grep(%r{/retry\z})
    end

    %w[done failed all].each do |status|
      it "#{status} では、まとめて再実行のボタンを出す" do
        get crawl_requests_admin_integrations_path(status: status)

        expect(bulk_form["method"]).to eq("post")
        expect(bulk_fields("[name=scope]").map { |b| b["value"] }).to contain_exactly("selected", "filtered")
      end
    end

    it "チェックと「やり直す」は完了・失敗の行にだけ出す" do
      get crawl_requests_admin_integrations_path(status: "all")

      expect(checkbox_ids).to contain_exactly(done.id, failed.id)
      expect(bulk_fields('[name="crawl_request_ids[]"]').size).to eq 2
      expect(retry_paths).to contain_exactly(retry_admin_crawl_request_path(done), retry_admin_crawl_request_path(failed))
    end

    %w[pending crawling].each do |status|
      it "#{status} では、チェックもまとめて再実行も出さない" do
        get crawl_requests_admin_integrations_path(status: status)

        expect(bulk_form).to be_nil
        expect(checkbox_ids).to be_empty
        expect(page.css("[name=scope]")).to be_empty
        expect(retry_paths).to be_empty
      end
    end

    it "まとめて再実行のフォームは、絞り込みの条件を送る" do
      get crawl_requests_admin_integrations_path(status: "done", q: "完了", crawled_before: "2026-05-01")

      sent = Rack::Utils.parse_query(URI(bulk_form["action"]).query)
      bulk_fields("input[type=hidden]").each { |i| sent[i["name"]] = i["value"] }
      expect(sent).to include("status" => "done", "q" => "完了", "crawled_before" => "2026-05-01")
    end

    it "「絞り込み結果を再実行」の確認の文に、上限・放送前・自動補充を書く" do
      get crawl_requests_admin_integrations_path(status: "done")

      button = bulk_fields("[name=scope][value=filtered]").first
      expect(button["data-turbo-confirm"]).to include("50", "放送前", "自動補充")
    end

    it "「10件追加」の確認の文に、除く条件を書く" do
      get crawl_requests_admin_integrations_path

      confirm = ->(strategy) do
        form = page.css("form").find { |f| f["action"].include?("strategy=#{strategy}") }
        (form.css("[data-turbo-confirm]").first || form)["data-turbo-confirm"]
      end
      expect(confirm.call("popular")).to include("放送前")
      expect(confirm.call("recent")).to include("100")
    end
  end

  describe "人気の作品から10件追加" do
    it "放送前の作品を追加しない" do
      aired = create(:anime, season: "2000-spring", watchers_count: 1)
      create(:anime, season: future_season, watchers_count: 9999)

      post bulk_enqueue_crawl_requests_admin_integrations_path(limit: 10, strategy: "popular")

      expect(CrawlRequest.all.map(&:anime)).to eq [ aired ]
    end
  end

  describe "最近の作品から10件追加" do
    it "100 人未満の作品を追加しない" do
      season = Anime.seasons_until(Date.current, years: 1).last
      enough = create(:anime, season: season, watchers_count: 100)
      create(:anime, season: season, watchers_count: 99)

      post bulk_enqueue_crawl_requests_admin_integrations_path(limit: 10, strategy: "recent")

      expect(CrawlRequest.all.map(&:anime)).to eq [ enough ]
    end
  end

  describe "管理者以外" do
    let!(:done) { request_for(status: :done) }

    it "一般ユーザーはまとめて再実行できない" do
      sign_in create(:user)

      post bulk_retry_admin_crawl_requests_path, params: { scope: "selected", crawl_request_ids: [ done.id ] }

      expect(response).to redirect_to(root_path)
      expect(done.reload).to be_done
    end

    it "未ログインはログイン画面へ" do
      sign_out admin

      post bulk_retry_admin_crawl_requests_path, params: { scope: "filtered", status: "all" }

      expect(response).to redirect_to(new_user_session_path)
      expect(done.reload).to be_done
    end
  end
end
