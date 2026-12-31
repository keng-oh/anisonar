require "rails_helper"

RSpec.describe DataChecks::DuplicateCharacters do
  let(:series) { create(:anime_series) }
  let(:anime) { create(:anime, anime_series: series) }

  def character(name, anime) = create(:artist, name:, artist_type: :character, anime:)

  it "同じシリーズの表記違いと声優違いを、理由を付けて拾う" do
    a = character("甲（声優A）", anime)
    b = character("甲（声優B）", create(:anime, anime_series: series))
    plain = character("甲", anime)

    findings = described_class.call

    expect(findings.map(&:record)).to eq([ a, b, plain ])
    expect(findings.first.detail).to eq("声優違い: 甲（声優B）（ID: #{b.id}）、表記違い: 甲（ID: #{plain.id}）")
  end

  it "シリーズの無い作品は、同じアニメの中で比べる" do
    lone = create(:anime)
    pair = [ character("甲（声優A）", lone), character("甲", lone) ]
    character("甲", create(:anime))

    expect(described_class.call.map(&:record)).to eq(pair)
  end

  it "名前も所属アニメも同じ組は出さず、同じシリーズの別の作品の同名は出す" do
    2.times { character("甲", anime) }
    expect(described_class.call).to be_empty

    character("甲", create(:anime, anime_series: series))
    expect(described_class.call.size).to eq(3)
  end
end
