require "rails_helper"

RSpec.describe "Sidekiq Web UI", type: :request do
  it "ログインしていなければログイン画面へ送る" do
    get "/sidekiq"

    expect(response).to redirect_to("/users/sign_in")
  end

  it "管理者でないユーザーには見せない" do
    sign_in create(:user)

    get "/sidekiq"

    expect(response).to have_http_status(:not_found)
  end

  it "管理者には見せる" do
    # 画面の中身は Redis を読む（CI には Redis が無い）。確かめたいのは Sidekiq まで通ることなので応答を差し替える
    allow(Sidekiq::Web).to receive(:call).and_return([ 200, {}, [ "sidekiq" ] ])
    sign_in create(:user, :admin)

    get "/sidekiq"

    expect(response).to have_http_status(:ok)
  end
end
