require "rails_helper"

RSpec.describe CoverImageResolveJob do
  def resolve(anime)
    described_class.perform_now(anime.id)
    anime.reload.cover_image_url
  end

  describe "題名と放送年の照合" do
    let(:anime) { create(:anime, title: "進撃の巨人 Season 2", season: "2017-spring") }
    let(:final_season) { anilist_media(id: 131681, title: "進撃の巨人 The Final Season Part 2", year: 2022) }
    let(:season2) { anilist_media(id: 20958, title: "進撃の巨人 Season 2", year: 2017) }

    it "題名も放送年も合う画像を保存する" do
      stub_anilist(results: [ season2 ])

      expect(resolve(anime)).to eq(anilist_cover_url(20958))
    end

    it "別の期の画像しか返らなければ、画像なしのままにする" do
      stub_anilist(results: [ final_season ])

      expect(resolve(anime)).to be_blank
    end

    it "別の期が先頭でも、後ろの候補にある合う作品の画像を保存する" do
      stub_anilist(results: [ final_season, season2 ])

      expect(resolve(anime)).to eq(anilist_cover_url(20958))
    end

    it "題名が合っても放送年が違う画像は保存しない" do
      stub_anilist(results: [ anilist_media(id: 1, title: "進撃の巨人 Season 2", year: 2022) ])

      expect(resolve(anime)).to be_blank
    end

    it "放送年が合っても題名が違う画像は保存しない" do
      stub_anilist(results: [ anilist_media(id: 2, title: "進撃！巨人中学校", year: 2017) ])

      expect(resolve(anime)).to be_blank
    end

    it "候補が無ければ画像なしのままにする" do
      stub_anilist(results: [])

      expect(resolve(anime)).to be_blank
    end

    it "全角と半角の違いは、同じ題名とみなす" do
      anime = create(:anime, title: "ご注文はうさぎですか？", season: "2014-spring")
      stub_anilist(results: [ anilist_media(id: 3, title: "ご注文はうさぎですか?", year: 2014) ])

      expect(resolve(anime)).to eq(anilist_cover_url(3))
    end
  end
end
