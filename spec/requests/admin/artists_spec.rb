require "rails_helper"

RSpec.describe "Admin::Artists", type: :request do
  before { sign_in create(:user, :admin) }

  describe "GET /admin/artists の種別の絞り込み" do
    let!(:actor) { create(:artist, name: "声優さん", artist_type: :person) }
    let!(:singer) { create(:artist, name: "歌手さん", artist_type: :person) }
    let!(:unit) { create(:artist, name: "ユニットさん", artist_type: :unit) }

    before do
      character = create(:artist, name: "キャラさん", artist_type: :character, anime: create(:anime))
      ArtistRelation.create!(from_artist: actor, to_artist: character, relation_type: :voice_of)
    end

    it "type=unit でユニットだけ" do
      get admin_artists_path(artist_type: "unit")
      expect(response.body).to include("ユニットさん")
      expect(response.body).not_to include("歌手さん", "キャラさん")
    end

    it "type=voice_actor で voice_of を持つ person だけ" do
      get admin_artists_path(artist_type: "voice_actor")
      expect(response.body).to include("声優さん")
      expect(response.body).not_to include("歌手さん", "ユニットさん", "キャラさん")
    end

    it "指定が無ければ全て" do
      get admin_artists_path
      expect(response.body).to include("歌手さん", "ユニットさん")
    end
  end

  describe "最後の編集者" do
    it "更新すると updated_by_user に管理者が入る" do
      artist = create(:artist)

      patch admin_artist_path(artist), params: { artist: { name: "新しい名前" } }

      expect(artist.reload.updated_by_user).to be_admin
    end
  end

  describe "更新の入力エラー" do
    it "例外にならず、編集画面に戻ってエラー・所属アニメの候補・見直しの結果が出る" do
      artist = create(:artist, artist_type: :person)
      create(:anime_song, song: create(:song, artist:), anime: create(:anime, title: "候補のアニメ"))
      create(:review_task, target: artist, status: :done, result: :needs_review, reason: "確度が high でない（low）",
                           proposal: { "artist_type" => "unit" }, decided_at: Time.current)

      patch admin_artist_path(artist), params: { artist: { name: "" } }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include("アーティスト名を入力してください", "候補のアニメ</option>", "確度が high でない（low）")
      expect(artist.reload.name).to be_present
    end
  end

  describe "見直し" do
    it "classified=unclassified で未調査だけ" do
      create(:artist, name: "未調査さん")
      create(:artist, name: "調査済みさん", classified_at: Time.current)

      get admin_artists_path(classified: "unclassified")

      expect(response.body).to include("未調査さん")
      expect(response.body).not_to include("調査済みさん")
    end

    it "編集画面に最新の見直しの結果が出る" do
      artist = create(:artist)
      create(:review_task, target: artist, status: :done, result: :needs_review, reason: "確度が high でない（low）",
                           proposal: { "artist_type" => "unit" }, decided_at: Time.current)

      get edit_admin_artist_path(artist)

      expect(response.body).to include("要確認", "確度が high でない（low）", "見直しで処理する")
    end
  end
end
