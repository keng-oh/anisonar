require "rails_helper"

RSpec.describe "利用規約・プライバシーポリシー・お問い合わせとフッター", type: :request do
  it "利用規約を表示する" do
    get terms_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("利用規約", "制定日", "掲載情報の正確さ", "外部サービス", "禁止事項", "本規約の変更")
  end

  it "プライバシーポリシーを表示する" do
    get privacy_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(
      "プライバシーポリシー", "Cloudflare Web Analytics", "Cookie", "お問い合わせ窓口", "本ポリシーの変更",
      "制定日", "Anisonar 運営者", "運営者の氏名・住所は、ご請求があった場合に遅滞なくお知らせします"
    )
  end

  describe "お問い合わせ" do
    before { allow(Rails.configuration.x).to receive(:contact_email).and_return(contact_email) }

    let(:contact_email) { "contact@example.com" }

    it "案内とプライバシーポリシーへのリンクを表示する" do
      get contact_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("お問い合わせ", "権利者の方からのご連絡", "返信できるとは限りません")
      assert_select "title", text: "お問い合わせ | Anisonar"
      assert_select "article a[href=?]", privacy_path, text: "プライバシーポリシー"
    end

    it "アドレスの文字列を HTML にそのまま出さず、JavaScript で組み立てる値と [at] 形式を出す" do
      get contact_path

      expect(response.body).not_to include(contact_email)
      assert_select "[data-contact=?]", Base64.strict_encode64(contact_email)
      assert_select "noscript", text: /contact \[at\] example\.com/
      expect(response.body).not_to include("準備中")
    end

    context "アドレスが未設定のとき" do
      let(:contact_email) { nil }

      it "準備中と表示する" do
        get contact_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("お問い合わせ先を準備中です")
        assert_select "[data-contact]", count: 0
      end
    end
  end

  it "利用規約とプライバシーポリシーの「お問い合わせ窓口」が問い合わせページへのリンクになっている" do
    get terms_path
    assert_select "article a[href=?]", contact_path, text: "お問い合わせ窓口", count: 2

    get privacy_path
    assert_select "article a[href=?]", contact_path, text: "お問い合わせ窓口", count: 1
  end

  it "一般向けページのフッターから各ページにリンクする" do
    anime = create(:anime)

    [ root_path, animes_path, anime_path(anime), terms_path, new_user_session_path ].each do |path|
      get path

      assert_select "footer a[href=?]", terms_path, text: "利用規約"
      assert_select "footer a[href=?]", privacy_path, text: "プライバシーポリシー"
      assert_select "footer a[href=?]", contact_path, text: "お問い合わせ"
      assert_select "footer", text: /©/
    end
  end

  it "管理画面にはフッターのリンクを出さない" do
    sign_in create(:user, :admin)
    get admin_root_path

    expect(response).to have_http_status(:ok)
    assert_select "a[href=?]", terms_path, count: 0
    assert_select "a[href=?]", privacy_path, count: 0
    assert_select "a[href=?]", contact_path, count: 0
  end
end
