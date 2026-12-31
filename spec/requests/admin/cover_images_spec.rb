require "rails_helper"

RSpec.describe "Admin のカバー画像の一括取得", type: :request do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  before do
    sign_in create(:user, :admin)
    stub_anilist(results: [])
  end

  def anime(watchers_count, **attributes)
    create(:anime, watchers_count:, season: "2020-spring", **attributes)
  end

  def enqueued_anime_ids
    enqueued_jobs.select { |job| job["job_class"] == "CoverImageResolveJob" }.map { |job| job["arguments"].first }
  end

  describe "一括取得の投入" do
    it "指定した件数を、画像の無い作品から人気順に 2 秒間隔で投入する" do
      animes = [ anime(30), anime(20), anime(10) ]
      anime(100, cover_image_url: "https://example.com/cover.jpg")

      post bulk_cover_image_resolve_admin_animes_path, params: { limit: 2 }

      expect(response).to redirect_to(cover_images_admin_integrations_path)
      expect(enqueued_anime_ids).to eq(animes.first(2).map(&:id))
      first, second = enqueued_jobs.map { |job| Time.zone.parse(job["scheduled_at"] || job["enqueued_at"]) }
      expect((second - first).round).to eq(2)
    end

    it "上限は 100 件" do
      101.times { |i| anime(i) }

      post bulk_cover_image_resolve_admin_animes_path, params: { limit: 1000 }

      expect(enqueued_anime_ids.size).to eq(100)
    end

    it "定期ジョブと同じく、試したばかりの作品を飛ばして次の作品を取る" do
      tried = anime(100)
      untried = anime(1)
      CoverImageResolveJob.perform_now(tried.id)

      post bulk_cover_image_resolve_admin_animes_path, params: { limit: 1 }

      expect(enqueued_anime_ids).to eq([ untried.id ])
    end
  end

  describe "画像一括取得の画面" do
    it "画像の無い作品の総数が、100 件を超えても分かる" do
      101.times { |i| anime(i) }
      anime(1, cover_image_url: "https://example.com/cover.jpg")

      get cover_images_admin_integrations_path

      expect(Nokogiri::HTML(response.body).text).to match(/(?<!\d)101\s*件/)
    end

    it "作品ごとに、試した日が分かる" do
      tried = anime(100, title: "試した作品")
      untried = anime(1, title: "まだの作品")
      travel_to(Time.zone.local(2026, 3, 4, 12)) { CoverImageResolveJob.perform_now(tried.id) }

      get cover_images_admin_integrations_path

      rows = Nokogiri::HTML(response.body).css("tr")
      date = %r{2026[-/.年]\s*0?3[-/.月]\s*0?4|0?3月\s*0?4日|03/04}
      expect(rows.find { |row| row.text.include?(tried.title) }.to_html).to match(date)
      expect(rows.find { |row| row.text.include?(untried.title) }.to_html).not_to match(date)
    end
  end
end
