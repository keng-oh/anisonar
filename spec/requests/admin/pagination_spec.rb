require 'rails_helper'

RSpec.describe "管理画面の一覧のページ送り", type: :request do
  before { sign_in create(:user, :admin) }

  # ページ送りのリンクを [ 文字, URL, class ] で返す
  def pagination_links
    Nokogiri::HTML(response.body).css(".join a.join-item").map { |a| [ a.text, a["href"], a["class"].squish ] }
  end

  {
    "楽曲"           => [ "/admin/songs/all", ->(n) { create_list(:song, n) } ],
    "アーティスト"   => [ "/admin/artists", ->(n) { create_list(:artist, n) } ],
    "アニメ"         => [ "/admin/animes", ->(n) { create_list(:anime, n) } ],
    "クロールキュー" => [ "/admin/integrations/crawl_requests", ->(n) { create_list(:crawl_request, n) } ]
  }.each do |name, (path, create_records)|
    describe name do
      it "2 ページ以上あると、絞り込み条件を引き継いだリンクが出る" do
        instance_exec(21, &create_records)

        get path, params: { q: "", sort: "newest" }

        expect(pagination_links).to eq([
          [ "«", "#", "join-item btn btn-sm btn-disabled" ],
          [ "1", "#{path}?q=&sort=newest&page=1", "join-item btn btn-sm btn-active" ],
          [ "2", "#{path}?q=&sort=newest&page=2", "join-item btn btn-sm" ],
          [ "»", "#{path}?q=&sort=newest&page=2", "join-item btn btn-sm" ]
        ])
      end

      it "1 ページに収まるときは出ない" do
        instance_exec(1, &create_records)

        get path

        expect(response).to have_http_status(:ok)
        expect(pagination_links).to be_empty
      end
    end
  end
end
