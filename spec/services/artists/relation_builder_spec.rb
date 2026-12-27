require "rails_helper"

RSpec.describe Artists::RelationBuilder do
  let(:user) { create(:user, :admin) }

  it "artist_id 指定ならそのアーティストを返す" do
    artist = create(:artist)
    expect(described_class.resolve(artist_id: artist.id, user: user)).to eq artist
  end

  it "同じ正規化名の既存があればそれを使う" do
    existing = create(:artist, name: "ＭＹＴＨ & ＲＯＩＤ", artist_type: :unit)
    expect { described_class.resolve(name: "MYTH & ROID", artist_type: "unit", user: user) }.not_to change(Artist, :count)
    expect(described_class.resolve(name: "MYTH & ROID", artist_type: "unit", user: user)).to eq existing
  end

  it "同じ正規化名が複数あれば、種別が合うものを優先する" do
    create(:artist, name: "Same Name", artist_type: :person)
    unit = create(:artist, name: "Same Name", artist_type: :unit)
    expect(described_class.resolve(name: "Same Name", artist_type: "unit", user: user)).to eq unit
  end

  it "無ければ作成者つきで作る" do
    artist = described_class.resolve(name: "新しい人", artist_type: "person", user: user)
    expect(artist).to be_persisted
    expect(artist.created_by_user).to eq user
    expect(artist).to be_person
  end

  it "character は所属アニメ付きで作る" do
    anime = create(:anime)
    artist = described_class.resolve(name: "後藤ひとり", artist_type: "character", anime_id: anime.id, user: user)
    expect(artist.anime).to eq anime
  end

  describe "所属アニメを指定したキャラクター" do
    let(:anime) { create(:anime) }
    let(:other_anime) { create(:anime) }

    def resolve(**attrs)
      described_class.resolve(name: "さくら", artist_type: "character", anime_id: anime.id, user: user, **attrs)
    end

    it "別のアニメの同名キャラクターは使わず、新しく作る" do
      other = create(:artist, name: "さくら", artist_type: :character, anime: other_anime)
      artist = nil
      expect { artist = resolve }.to change(Artist, :count).by(1)
      expect(artist).not_to eq other
      expect(artist).to have_attributes(artist_type: "character", anime: anime)
    end

    it "同じアニメの同名キャラクターは再利用する（フォームから届く文字列の ID でも）" do
      create(:artist, name: "さくら", artist_type: :character, anime: other_anime)
      existing = create(:artist, name: "さくら", artist_type: :character, anime: anime)
      expect(resolve).to eq existing
      expect(resolve(anime_id: anime.id.to_s)).to eq existing
    end

    context "同じシリーズの別の作品にいるとき" do
      let(:series) { create(:anime_series) }
      let(:anime) { create(:anime, anime_series: series) }
      let!(:sibling) { create(:artist, name: "さくら", artist_type: :character, anime: create(:anime, anime_series: series)) }

      it "再利用する" do
        expect { expect(resolve).to eq sibling }.not_to change(Artist, :count)
      end

      it "指定したアニメにもいれば、そちらを優先する" do
        exact = create(:artist, name: "さくら", artist_type: :character, anime: anime)
        expect(resolve).to eq exact
      end
    end

    it "同名の個人がいれば、これまでどおりそれを返す" do
      create(:artist, name: "さくら", artist_type: :character, anime: other_anime)
      person = create(:artist, name: "さくら", artist_type: :person)
      expect { expect(resolve).to eq person }.not_to change(Artist, :count)
    end

    it "所属アニメの指定が空なら、これまでどおり名前だけで探す" do
      other = create(:artist, name: "さくら", artist_type: :character, anime: other_anime)
      expect(resolve(anime_id: "")).to eq other
    end
  end
end
