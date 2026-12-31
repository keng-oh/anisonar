require "rails_helper"

# 表示名は ja.yml の enums だけに書く。値を足したときに訳を忘れると、ここで落ちる
RSpec.describe "管理画面の表示名", type: :request do
  before { sign_in create(:user, :admin) }

  def option_labels(name)
    Nokogiri::HTML(response.body).css("select[name='#{name}'] option").to_h { |option| [ option["value"], option.text ] }
  end

  it "ja.yml に全部の値の表示名がある" do
    { song_type: AnimeSong.song_types, anime_media_type: Anime.media_types, anime_status: Anime.statuses,
      crawl_request_status: CrawlRequest.statuses, user_role: User.roles }.each do |name, values|
      values.each_key { |value| expect(I18n.exists?("enums.#{name}.#{value}", :ja)).to be(true), "enums.#{name}.#{value} が無い" }
    end
  end

  it "アニメの一覧と編集" do
    anime = create(:anime, media_type: :movie, status: :finished)

    get admin_animes_path
    expect(option_labels("media_type")).to include("movie" => "劇場版", "special" => "スペシャル")
    expect(option_labels("status")).to include("airing" => "放送中", "finished" => "放送終了")
    expect(option_labels("crawl")).to include("waiting" => "未着手・クロール中", "done" => "完了", "failed" => "失敗")

    get edit_admin_anime_path(anime)
    expect(option_labels("anime[media_type]")).to include("movie" => "劇場版")
  end

  it "クロールキュー" do
    create(:crawl_request, status: :pending)

    get crawl_requests_admin_integrations_path
    expect(option_labels("status")).to eq("pending" => "未着手", "crawling" => "クロール中", "done" => "完了", "failed" => "失敗", "all" => "全て")
    expect(Nokogiri::HTML(response.body).css("td .badge").map(&:text)).to include("未着手")
  end

  it "曲のフォームの種別は、アニメとシリーズの両方が全部の種別を出す" do
    get new_admin_song_path

    selects = Nokogiri::HTML(response.body).css("template select").map { |select| select.css("option").to_h { |o| [ o["value"], o.text ] } }
    expected = AnimeSong.song_types.keys.index_with { |type| I18n.t("enums.song_type.#{type}") }
    expect(selects).to eq [ expected, expected ]
  end

  it "マイページのロール" do
    get mypage_path
    expect(response.body).to include("管理者")
  end
end
