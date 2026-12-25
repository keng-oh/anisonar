require "rails_helper"

RSpec.describe "利用規約・プライバシーポリシーとフッター", type: :request do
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

  it "一般向けページのフッターから両ページにリンクする" do
    anime = create(:anime)

    [ root_path, animes_path, anime_path(anime), new_user_session_path ].each do |path|
      get path

      assert_select "footer a[href=?]", terms_path, text: "利用規約"
      assert_select "footer a[href=?]", privacy_path, text: "プライバシーポリシー"
      assert_select "footer", text: /©/
    end
  end

  it "管理画面にはフッターのリンクを出さない" do
    sign_in create(:user, :admin)
    get admin_root_path

    expect(response).to have_http_status(:ok)
    assert_select "a[href=?]", terms_path, count: 0
    assert_select "a[href=?]", privacy_path, count: 0
  end
end
