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

    describe "表記の違う同じキャラクター" do
      def character(name, anime: self.anime) = create(:artist, name:, artist_type: :character, anime:)
      def person_in_work(name) = create(:artist, name:).tap { |person| create(:anime_song, anime:, song: create(:song, artist: person)) }

      it "かっこの有無や CV: の違いなら、同じシリーズのものも含めて再利用する" do
        anime.update!(anime_series: create(:anime_series))
        sakura = character("さくら（声優A）", anime: create(:anime, anime_series: anime.anime_series))

        expect { expect(resolve).to eq sakura }.not_to change(Artist, :count)
        expect(resolve(name: "さくら (CV: 声優A)")).to eq sakura
      end

      it "別の作品のキャラクターは使わない" do
        other = character("さくら（声優A）", anime: other_anime)
        expect(resolve).not_to eq other
      end

      it "声優だけが違うなら、新しく作る" do
        character("さくら（声優A）")
        expect { resolve(name: "さくら（声優B）") }.to change(Artist, :count).by(1)
        expect { resolve(name: "さくら", voice_names: [ "声優C" ]) }.to change(Artist, :count).by(1)
      end

      it "voice_of の声優とも比べる" do
        sakura = character("さくら")
        ArtistRelation.create!(from_artist: create(:artist, name: "声優A"), to_artist: sakura, relation_type: :voice_of)

        expect(resolve(name: "さくら（声優A）")).to eq sakura
        expect(resolve(name: "さくら（声優B）")).not_to eq sakura
      end

      context "声優違いのキャラクターが 2 件いるとき" do
        let!(:a) { character("さくら（声優A）") }
        let!(:b) { character("さくら（声優B）") }

        it "声優が分かれば、そのキャラクターを使う" do
          expect(resolve(name: "さくら (CV: 声優A)")).to eq a
          expect(resolve(voice_names: [ "声優B" ])).to eq b
        end

        it "声優の手がかりが無ければ、決めずにエラーにする" do
          expect { resolve }.to raise_error(described_class::Undecided, /ID: #{a.id}.*ID: #{b.id}/)
        end

        it "すでに結びついた相手がいればそれを使い、対象自身は候補にしない" do
          expect(resolve(linked_ids: [ b.id ])).to eq b
          expect(resolve(except: a)).to eq b
        end
      end

      it "同名の個人より、表記の違うキャラクターを優先する" do
        create(:artist, name: "さくら")
        sakura = character("さくら（声優A）")
        expect(resolve).to eq sakura
      end

      it "取り込みのままの個人は、許したときだけ返し、それ以外はエラーにする" do
        person = person_in_work("さくら（声優A）")

        expect(resolve(allow_untouched_people: true)).to eq person
        expect { resolve }.to raise_error(described_class::Undecided, /ID: #{person.id}/)
      end

      it "所属アニメの指定が空なら、表記の違うものは探さない" do
        character("さくら（声優A）")
        expect(Artist.where(normalized_name: "さくら")).to be_empty
        expect { resolve(anime_id: "") }.to raise_error(ActiveRecord::RecordInvalid)
      end
    end
  end
end
