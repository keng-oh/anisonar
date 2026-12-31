require 'rails_helper'

RSpec.describe DataChecks::NoisySongTitles do
  it "曲名に混入物がある曲を拾い、当たった文字列を示す" do
    song = create(:song, title: "青春コンプレックス (TV size)")

    findings = described_class.call
    expect(findings.map(&:record)).to eq([ song ])
    expect(findings.first.detail).to include("TV size")
  end

  it "混入物の無い曲は拾わない" do
    create(:song, title: "青春コンプレックス")
    create(:song, title: "Institution")

    expect(described_class.call).to be_empty
  end

  it "off vocal・カラオケも拾う" do
    a = create(:song, title: "曲 -off vocal-")
    b = create(:song, title: "曲（カラオケ）")

    expect(described_class.call.map(&:record)).to contain_exactly(a, b)
  end

  it "管理者が登録した曲は拾わない" do
    create(:song, title: "曲 (TV size)", created_by_user: create(:user, :admin))
    create(:song, title: "曲 -off vocal-", created_by_user: create(:user, :admin))

    expect(described_class.call).to be_empty
  end

  it "AI が登録した曲と、登録者の記録が無い曲は拾う。管理者が後から編集しただけの曲も拾う" do
    bot = create(:user, email: User::AI_USER_EMAIL, role: :ai)
    by_ai = create(:song, title: "曲A (TV size)", created_by_user: bot)
    unknown = create(:song, title: "曲B (TV size)", created_by_user: nil)
    edited = create(:song, title: "曲C (TV size)", created_by_user: bot, updated_by_user: create(:user, :admin))

    expect(described_class.call.map(&:record)).to contain_exactly(by_ai, unknown, edited)
  end
end
