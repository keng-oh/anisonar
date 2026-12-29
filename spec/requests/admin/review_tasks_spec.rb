require 'rails_helper'

RSpec.describe "Admin::ReviewTasks", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:anime) { create(:anime, title: "このすば") }
  let(:artist) { create(:artist, name: "アクア（雨宮天）") }
  let(:proposal) do
    { "artist_type" => "character", "anime_id" => anime.id, "confidence" => "medium", "evidence" => "アクア（声 - 雨宮天）",
      "relations" => [ { "relation_type" => "voice_of", "role" => "voice_actor", "name" => "雨宮天" } ] }
  end
  let!(:task) do
    create(:review_task, target: artist, status: :done, result: :needs_review, proposal:, confidence: "medium",
                         reason: "確度が high でない（medium）", evidence: "アクア（声 - 雨宮天）", sources: [ "https://ja.wikipedia.org/wiki/x" ],
                         decided_at: Time.current)
  end

  before { create(:anime_song, anime:, song: create(:song, artist:)) }

  context "管理者" do
    before { sign_in admin }

    it "index に種類ごとの件数と要確認の一覧が出る" do
      create(:review_task, status: :done, result: :applied, decided_at: Time.current)
      create(:review_task)

      get admin_review_tasks_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("アーティストの種別と関係", "アクア（雨宮天）", "このすば", "声優: 雨宮天", "確度が high でない",
                                       "https://ja.wikipedia.org/wiki/x", edit_admin_artist_path(artist))
    end

    it "要確認の一覧と件数には、同じアーティストの最新の 1 件だけが出る" do
      latest = create(:review_task, target: artist, status: :done, result: :needs_review, decided_at: Time.current)
      resolved = create(:artist)
      old = create(:review_task, target: resolved, status: :done, result: :needs_review, decided_at: Time.current)
      create(:review_task, target: resolved, status: :done, result: :applied, decided_at: Time.current)

      get admin_review_tasks_path

      page = response.parsed_body
      expect(page.css("a").select { |a| a.text == "開く" }.map { |a| a["href"] }).to eq([ admin_review_task_path(latest) ])
      expect(page.at_css("a[href='#{admin_review_tasks_path(kind: "artist_classification", result: "needs_review")}']").text).to eq("1")
      expect(page.at_css(".badge-warning").text).to eq("1")
      expect([ task, old ].map { |t| t.reload.result }).to all(eq("needs_review"))
    end

    it "結果で絞り込める" do
      get admin_review_tasks_path(result: "applied")

      expect(response.body).not_to include("確度が high でない")
    end

    it "show に提案の詳細と処理のボタンが出る" do
      get admin_review_task_path(task)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("この内容で適用", "却下", "アクア（声 - 雨宮天）")
    end

    describe "一括で見直す" do
      it "未調査のアーティストのタスクを積み、件数を出す（処理待ちのものは飛ばす）" do
        create(:artist)
        create(:review_task, target: create(:artist))

        # artist は要確認のタスクがあるが、人が選んで積むので含める
        expect { post admin_review_tasks_path(kind: "artist_classification") }.to change(ReviewTask, :count).by(2)
        expect(flash[:notice]).to include("2 件")
      end

      it "未知の種類は 404" do
        post admin_review_tasks_path(kind: "unknown")

        expect(response).to have_http_status(:not_found)
      end
    end

    describe "この内容で適用" do
      let!(:ai_bot) { create(:user, email: User::AI_USER_EMAIL, role: :ai) }

      it "確度が medium でも適用し、処理した人を記録する" do
        post apply_admin_review_task_path(task)

        expect(response).to redirect_to(admin_review_tasks_path(kind: "artist_classification"))
        expect(task.reload).to have_attributes(result: "applied", resolved_by_user: admin)
        expect(artist.reload).to be_character
        expect(artist.updated_by_user).to eq(admin)
      end

      it "検証に通らなければ変えずに理由を出す" do
        task.update!(proposal: proposal.merge("anime_id" => create(:anime).id))

        post apply_admin_review_task_path(task)

        expect(response).to redirect_to(admin_review_task_path(task))
        expect(flash[:alert]).to include("所属アニメが候補に無い")
        expect(task.reload.result).to eq("needs_review")
        expect(artist.reload).to be_person
      end
    end

    it "却下すると dismissed になり、対象を調査済みにする" do
      post dismiss_admin_review_task_path(task)

      expect(task.reload).to have_attributes(result: "dismissed", resolved_by_user: admin)
      expect(artist.reload.classified_at).to be_present
    end
  end

  context "一般ユーザー" do
    before { sign_in create(:user) }

    it "index はリダイレクトされる" do
      get admin_review_tasks_path

      expect(response).to redirect_to(root_path)
    end

    it "却下できない" do
      post dismiss_admin_review_task_path(task)

      expect(task.reload.result).to eq("needs_review")
    end
  end
end
