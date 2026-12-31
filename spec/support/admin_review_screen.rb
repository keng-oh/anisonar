# 管理画面の確認まわり（見直し・メニュー・ダッシュボード）のリクエストスペックの補助。
# ルート名やパラメータ名に依存しないように、画面に出ているリンクとボタンをたどって操作する
module AdminReviewScreen
  KEEP_LABEL = "今のままでよい".freeze
  FIX_LABEL = "曲を直す".freeze

  def page_main = response.parsed_body.at_css("main")

  def sidebar
    page = response.parsed_body
    page.at_css(".drawer-side") || page.at_css("aside")
  end

  # 付け替えで要確認になった曲を、元の紐づけと一緒に作る。from_anime が nil ならシリーズに直接の紐づけ
  def create_reattach_review(title:, series:, from_anime: nil, reason: "資料に記載が無い")
    song = create(:song, title:)
    link = if from_anime
      create(:anime_song, anime: from_anime, song:)
    else
      create(:series_song, anime_series: series, song:)
    end
    request = create(:attribution_request, anime_series: series, status: :done)
    decision = create(:attribution_decision, attribution_request: request, song:, from_anime:,
                                             result: :needs_review, reason:, decided_at: Time.current)
    { song:, link:, decision: }
  end

  def create_artist_review(name:)
    create(:review_task, target: create(:artist, name:), status: :done, result: :needs_review, decided_at: Time.current)
  end

  # 見直しを開き、「曲の付け替え」のタブを選ぶ
  def open_reattach_tab
    get admin_review_tasks_path
    expect(response).to have_http_status(:ok)
    tab = page_main.css("a[href]").find { |a| a.text.include?("曲の付け替え") && !a.text.include?("履歴") }
    # 画面内で切り替えるタブなら、開いたページに内容がある
    return unless tab

    get tab["href"]
    expect(response).to have_http_status(:ok)
  end

  def fix_link(song)
    page_main.css("a[href]").find do |a|
      a.text.strip == FIX_LABEL && a["href"].split("?").first == edit_admin_song_path(song)
    end
  end

  # 曲の行にある「今のままでよい」のフォームを、送信する内容にして返す
  def keep_form(song)
    node = fix_link(song)
    expect(node).to be_present, "「#{song.title}」の「#{FIX_LABEL}」が見直しに無い"

    while (node = node.parent) && node.element?
      forms = node.css("form").select { |form| keep_button(form) }
      next if forms.empty?

      expect(forms.size).to eq(1), "「#{song.title}」の行の「#{KEEP_LABEL}」が 1 つに決まらない"
      return form_request(forms.first)
    end
    raise "「#{song.title}」の行に「#{KEEP_LABEL}」が無い"
  end

  def submit(form)
    public_send(form[:method], form[:path], params: form[:params])
  end

  # 画面のボタンで「今のままでよい」を押し、移った先まで開く
  def press_keep(song)
    open_reattach_tab
    submit(keep_form(song))
    expect(response).to have_http_status(:redirect)
    follow_redirect!
    expect(response).to have_http_status(:ok)
  end

  # メニューの「見直し」に出ている数字
  def menu_review_counts
    link = sidebar.css("a[href]").find { |a| a["href"] == admin_review_tasks_path }
    expect(link).to be_present, "メニューに見直しが無い"
    link.text.scan(/\d+/)
  end

  private

    def keep_button(form)
      form.css("button, input[type=submit]").find { |b| (b.name == "input" ? b["value"] : b.text).to_s.strip == KEEP_LABEL }
    end

    def form_request(form)
      fields = form.css("input[type=hidden]").to_h { |input| [ input["name"], input["value"] ] }
      button = keep_button(form)
      fields[button["name"]] = button["value"] if button["name"]
      method = fields.delete("_method") || form["method"] || "get"
      fields.delete("authenticity_token")
      { method: method.downcase.to_sym, path: form["action"], params: fields }
    end
end

RSpec.configure do |config|
  config.include AdminReviewScreen, type: :request
end
