require "rails_helper"

RSpec.describe AnimeSeries, type: :model do
  describe ".search" do
    let!(:series) { create(:anime_series, name: "星空シリーズ", name_en: "Starry Series") }

    before { create(:anime_series, name: "無関係") }

    it "名前・英語名の部分一致で探す" do
      expect(described_class.search("星空")).to contain_exactly(series)
      expect(described_class.search("starry")).to contain_exactly(series)
    end

    it "% をワイルドカードとして扱わない" do
      expect(described_class.search("%")).to be_empty
    end
  end
end
