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
    sign_in create(:user, :admin)

    get "/sidekiq"

    expect(response).to have_http_status(:ok)
  end
end
