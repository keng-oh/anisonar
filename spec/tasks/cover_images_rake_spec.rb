require "rails_helper"
require "rake"

RSpec.describe "cover_images の、誤った画像を外す rake タスク" do
  include ActiveJob::TestHelper

  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  let(:task) { Rake::Task["cover_images:remove_mismatched"] }

  # 後続の処理をジョブに積む作りでも結果を見られるように、ジョブも実行する
  def run_task(target = task)
    target.reenable
    original = $stdout
    $stdout = StringIO.new
    perform_enqueued_jobs { target.invoke }
  ensure
    $stdout = original if original
  end

  def anime(title, image_url, season: "2017-spring")
    create(:anime, title:, season:, cover_image_url: image_url)
  end

  let(:final_season) { anilist_media(id: 131681, title: "進撃の巨人 The Final Season Part 2", year: 2022) }
  let(:season2) { anilist_media(id: 20958, title: "進撃の巨人 Season 2", year: 2017) }

  it "題名や放送年が合わない AniList の画像だけを外す" do
    wrong_title = anime("進撃！巨人中学校", anilist_cover_url(131681), season: "2022-winter")
    wrong_year = anime("進撃の巨人 The Final Season Part 2", anilist_cover_url(131681), season: "2013-spring")
    correct = anime("進撃の巨人 Season 2", anilist_cover_url(20958))
    # 検索の上位は別の期でも、付いている画像は URL の作品 ID で照合する
    stub_anilist(results: [ final_season ], library: [ final_season, season2 ])

    run_task

    expect(wrong_title.reload.cover_image_url).to be_blank
    expect(wrong_year.reload.cover_image_url).to be_blank
    expect(correct.reload.cover_image_url).to eq(anilist_cover_url(20958))
  end

  it "確認だけのタスクは、合わない画像があっても何も保存しない" do
    anime("進撃！巨人中学校", anilist_cover_url(131681), season: "2022-winter")
    anime("進撃の巨人 Season 2", anilist_cover_url(20958))
    stub_anilist(library: [ final_season, season2 ])
    before = Anime.order(:id).map(&:attributes)

    run_task(Rake::Task["cover_images:preview_mismatched"])

    expect(a_request(:post, FakeAnilist::ENDPOINT)).to have_been_made.at_least_once
    expect(Anime.order(:id).map(&:attributes)).to eq(before)
  end

  it "AniList 以外の画像には触らない" do
    other = anime("手で入れた作品", "https://example.com/images/bx131681-cover.jpg")
    stub_anilist(library: [ final_season ])

    run_task

    expect(other.reload.cover_image_url).to eq("https://example.com/images/bx131681-cover.jpg")
  end

  it "1 回で引ける件数（50 件）を超えても、すべて照合する" do
    library = (1..51).map { |i| anilist_media(id: i, title: "別の作品#{i}", year: 2000) }
    animes = (1..51).map { |i| anime("作品#{i}", anilist_cover_url(i)) }
    stub_anilist(library:)

    run_task

    expect(animes.map { |a| a.reload.cover_image_url }).to all(be_blank)
  end

  it "AniList に通信できないときは、画像を外さない" do
    target = anime("進撃の巨人 Season 2", anilist_cover_url(20958))
    stub_request(:post, FakeAnilist::ENDPOINT).to_return(status: 500, body: "")
    task # タスクがあることを、例外を握る前に確かめる

    begin
      run_task
    rescue StandardError, SystemExit
      nil
    end

    expect(target.reload.cover_image_url).to eq(anilist_cover_url(20958))
  end
end
