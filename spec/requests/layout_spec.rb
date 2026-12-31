require "rails_helper"

RSpec.describe "一般向けページのヘッダーとフッター", type: :request do
  let(:doc) { response.parsed_body }

  def links(selector) = doc.css("#{selector} a").map { |a| a["href"] }

  it "どのページでも、ヘッダーはロゴと「作品を探す」だけにする" do
    [ root_path, animes_path, terms_path, anime_path(create(:anime)), anime_series_path(create(:anime_series)) ].each do |path|
      get path
      expect(response.parsed_body.css("body > header a").map { |a| a["href"] }).to eq([ root_path, animes_path ])
      expect(response.parsed_body.at_css("body > header").text).to include("作品を探す")
    end
  end

  it "未ログインなら、フッターにログインを出す" do
    get animes_path
    expect(links("footer")).to include(new_user_session_path)
    expect(links("footer")).not_to include(mypage_path, admin_root_path)
  end

  it "ログイン中は、フッターからマイページへ移れ、ログアウトできる" do
    sign_in create(:user)
    get animes_path
    expect(links("footer")).to include(mypage_path)
    expect(links("footer")).not_to include(admin_root_path, new_user_session_path)
    expect(doc.at_css("footer form")["action"]).to eq(destroy_user_session_path)
  end

  it "管理者は、フッターから管理画面へ移れる" do
    sign_in create(:user, :admin)
    get animes_path
    expect(links("footer")).to include(admin_root_path)
  end
end
