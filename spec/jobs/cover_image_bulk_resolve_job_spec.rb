require "rails_helper"

RSpec.describe CoverImageBulkResolveJob do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 6, 1, 12) }

  before do
    travel_to(now)
    stub_anilist(results: [])
  end

  def anime(watchers_count, **attributes)
    create(:anime, watchers_count:, season: "2020-spring", **attributes)
  end

  def resolve_jobs
    enqueued_jobs.select { |job| job["job_class"] == "CoverImageResolveJob" }
  end

  # 定期ジョブを 1 回動かし、投入された作品の id を順に返す（投入されたジョブは実行しない）
  def enqueued_anime_ids
    clear_enqueued_jobs
    described_class.perform_now
    resolve_jobs.map { |job| job["arguments"].first }
  end

  # days 日前に画像を取りに行った状態にする
  def try_days_ago(anime, days)
    travel_to(now - days.days) { CoverImageResolveJob.perform_now(anime.id) }
    travel_to(now)
  end

  it "画像の無い作品を人気順に 50 件まで、2 秒間隔で投入する" do
    animes = (1..51).map { |i| anime(1000 - i, cover_image_url: i.odd? ? "" : nil) }
    anime(5000, cover_image_url: "https://example.com/cover.jpg")

    expect(enqueued_anime_ids).to eq(animes.first(50).map(&:id))
    times = resolve_jobs.map { |job| Time.zone.parse(job["scheduled_at"] || job["enqueued_at"]) }
    expect(times.each_cons(2).map { |a, b| (b - a).round }).to all(eq(2))
  end

  it "見つからない作品が上位を埋めていても、次の回は次の作品へ進む" do
    unfindable = (1..50).map { |i| anime(1000 - i) }
    findable = anime(1, title: "次の作品")
    stub_anilist(results: [ anilist_media(id: 10, title: "次の作品", year: 2020) ])

    perform_enqueued_jobs { described_class.perform_now }
    expect(findable.reload.cover_image_url).to be_blank

    perform_enqueued_jobs { described_class.perform_now }
    expect(findable.reload.cover_image_url).to eq(anilist_cover_url(10))
    expect(unfindable.map { |a| a.reload.cover_image_url }).to all(be_blank)
  end

  it "合う作品が無かったものは、30 日たつ前には試さない" do
    tried = anime(100)
    try_days_ago(tried, 29)

    expect(enqueued_anime_ids).to be_empty
  end

  it "合う作品が無かったものは、30 日たったらもう一度試す" do
    tried = anime(100)
    try_days_ago(tried, 30)

    expect(enqueued_anime_ids).to eq([ tried.id ])
  end

  it "別の期の画像しか返らなかった作品も、試したものとして扱う" do
    target = anime(100, title: "進撃の巨人 Season 2")
    stub_anilist(results: [ anilist_media(id: 11, title: "進撃の巨人 The Final Season Part 2", year: 2022) ])
    CoverImageResolveJob.perform_now(target.id)

    expect(target.reload.cover_image_url).to be_blank
    expect(enqueued_anime_ids).to be_empty
  end

  it "まだ試していない作品を先に取り、残りの枠で再び試す" do
    retried = anime(1000)
    try_days_ago(retried, 31)
    untried = [ anime(2), anime(1) ]

    expect(enqueued_anime_ids).to eq(untried.map(&:id) + [ retried.id ])
  end

  it "まだ試していない作品で枠が埋まれば、再び試す作品は入れない" do
    retried = anime(5000)
    try_days_ago(retried, 31)
    untried = (1..50).map { |i| anime(1000 - i) }

    expect(enqueued_anime_ids).to eq(untried.map(&:id))
  end

  {
    "レート制限（429）" => ->(stub) { stub.to_return(status: 429, body: { errors: [ { message: "Too Many Requests." } ] }.to_json, headers: { "Content-Type" => "application/json" }) },
    "サーバーエラー（500）" => ->(stub) { stub.to_return(status: 500, body: "") },
    "タイムアウト" => ->(stub) { stub.to_timeout },
    "接続の失敗" => ->(stub) { stub.to_raise(Faraday::ConnectionFailed.new("failed")) }
  }.each do |label, failure|
    it "#{label}のときは試したことにせず、次の回に試す" do
      target = anime(100)
      failure.call(stub_request(:post, FakeAnilist::ENDPOINT))

      # ジョブが例外を握るか投げ直すかは問わない
      begin
        CoverImageResolveJob.perform_now(target.id)
      rescue StandardError
        nil
      end

      expect(a_request(:post, FakeAnilist::ENDPOINT)).to have_been_made.at_least_once
      expect(enqueued_anime_ids).to eq([ target.id ])
    end
  end
end
