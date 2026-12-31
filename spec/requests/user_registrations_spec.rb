require "rails_helper"

RSpec.describe "会員登録の閉鎖", type: :request do
  describe "新規登録" do
    it "GET /users/sign_up は 404" do
      get "/users/sign_up"
      expect(response).to have_http_status(:not_found)
    end

    it "POST /users ではアカウントが作れない" do
      expect {
        post "/users", params: { user: { email: "new@example.com", password: "password123", password_confirmation: "password123" } }
      }.not_to change(User, :count)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "一般向けの画面" do
    it "ログイン画面に新規登録リンクが出ない" do
      get "/users/sign_in"
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("新規登録")
    end

    it "パスワード再設定画面が開ける" do
      get "/users/password/new"
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("新規登録")
    end
  end

  describe "管理者のログイン" do
    it "ログインして管理画面を開ける" do
      admin = create(:user, :admin, password: "password123", password_confirmation: "password123")
      post "/users/sign_in", params: { user: { email: admin.email, password: "password123" } }
      get "/admin"
      expect(response).to have_http_status(:ok)
    end
  end

  describe "アカウント編集" do
    let(:user) { create(:user, password: "password123", password_confirmation: "password123") }

    before { sign_in user }

    it "GET /users/edit が開ける" do
      get "/users/edit"
      expect(response).to have_http_status(:ok)
    end

    it "パスワードを変更できる" do
      patch "/users", params: { user: { current_password: "password123", password: "newpassword456", password_confirmation: "newpassword456" } }
      expect(response).to have_http_status(:redirect)
      expect(user.reload.valid_password?("newpassword456")).to be true
    end

    it "アカウントを削除できる" do
      expect { delete "/users" }.to change(User, :count).by(-1)
      expect(response).to have_http_status(:redirect)
      expect(User.exists?(user.id)).to be false
    end
  end
end
