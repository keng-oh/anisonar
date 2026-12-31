require "rails_helper"

RSpec.describe Albums::ArtistResolver do
  include ActiveJob::TestHelper

  let(:user) { create(:user, :admin) }
  let(:series) { create(:anime_series) }
  let(:anime) { create(:anime, anime_series: series) }
  let(:sibling) { create(:anime, anime_series: series) }
  let(:other_anime) { create(:anime, anime_series: create(:anime_series)) }
  let(:resolver) { described_class.new(anime: anime, user: user) }

  # [ spotify_artist_id, 名前 ] の並びを、トラックの artists の形にする
  def credits(*pairs) = pairs.map { |id, name| { "id" => id, "name" => name } }

  def person(name, spotify_id = nil) = create(:artist, name: name, spotify_artist_id: spotify_id)

  def character(name, on: anime, spotify_id: nil)
    create(:artist, name: name, artist_type: :character, anime: on, spotify_artist_id: spotify_id)
  end

  def joint(name, members = [])
    create(:artist, name: name, artist_type: :joint).tap do |artist|
      members.each { |member| ArtistRelation.create!(from_artist: member, to_artist: artist, relation_type: :credited_in) }
    end
  end

  def counts = [ Artist.count, ArtistRelation.count ]

  # find は何も書き込まずに返し、resolve! も同じアーティストを新しく作らずに返す
  def expect_resolved_to(artist, track_artists)
    artist
    expect { expect(resolver.find(track_artists)).to eq(artist) }.not_to change { [ counts, artist.reload.attributes ] }
    expect { expect(resolver.resolve!(track_artists)).to eq(artist) }.not_to change { Artist.count }
  end

  def expect_not_found(track_artists)
    expect { expect(resolver.find(track_artists)).to be_nil }.not_to change { counts }
  end

  describe "1 人のトラック" do
    it "Spotify ID が一致するアーティストを、名前が違っても返す" do
      artist = person("藍井エイル", "eir")
      person("Eir Aoi")

      expect_resolved_to(artist, credits([ "eir", "Eir Aoi" ]))
    end

    it "ID の無い「CV:」などの表記が違う同名に寄せて、ID を補完する。updated_by_user は変えない" do
      artist = character("アクア（雨宮天）")
      track_artists = credits([ "aqua", "アクア (CV: 雨宮 天)" ])

      expect_resolved_to(artist, track_artists)

      expect(artist.reload).to have_attributes(spotify_artist_id: "aqua", name: "アクア（雨宮天）", updated_by_user: nil)
    end

    it "正規化した名前が一致するものを、「CV:」を除いて一致するものより優先する" do
      person("アクア（雨宮天）")
      exact = person("アクア（CV:雨宮天）")

      expect(resolver.find(credits([ "aqua", "アクア (CV: 雨宮 天)" ]))).to eq(exact)
    end

    it "同じ名前が複数あれば id の小さいものを返す" do
      first = person("藍井エイル")
      person("藍井エイル")

      expect(resolver.find(credits([ "eir", "藍井エイル" ]))).to eq(first)
    end

    it "連名（joint）には寄せない" do
      joint("藍井エイル")

      expect_not_found(credits([ "eir", "藍井エイル" ]))
    end

    it "別の Spotify ID を持つ同名には寄せず、ID 付きの person を作る。updated_by_user は空" do
      other = person("LiSA", "other")
      track_artists = credits([ "lisa", "LiSA" ])
      expect_not_found(track_artists)

      artist = resolver.resolve!(track_artists)

      expect(artist).not_to eq(other)
      expect(artist).to be_persisted.and have_attributes(
        name: "LiSA", artist_type: "person", spotify_artist_id: "lisa", created_by_user: user, updated_by_user: nil
      )
      expect(other.reload.spotify_artist_id).to eq("other")
    end

    it "別の作品の同名キャラクターには寄せない" do
      other = character("アクア", on: other_anime)
      track_artists = credits([ "aqua", "アクア" ])
      expect_not_found(track_artists)

      expect(resolver.resolve!(track_artists)).not_to eq(other)
      expect(other.reload.spotify_artist_id).to be_nil
    end

    it "同じシリーズの別の作品のキャラクターには寄せる" do
      artist = character("アクア", on: sibling)

      expect_resolved_to(artist, credits([ "aqua", "アクア" ]))
    end

    it "同じ取り込みで作ったアーティストを次も返す" do
      first = resolver.resolve!(credits([ "eir", "藍井エイル" ]))

      expect { expect(resolver.resolve!(credits([ "eir", "藍井エイル" ]))).to eq(first) }.not_to change { Artist.count }
      expect(resolver.find(credits([ "eir", "藍井エイル" ]))).to eq(first)
    end

    context "同じキャラクターの表記違い" do
      it "「アクア」の名義は「アクア（雨宮天）」に寄せて、ID を補完する" do
        artist = character("アクア（雨宮天）")

        expect_resolved_to(artist, credits([ "aqua", "アクア" ]))

        expect(artist.reload).to have_attributes(spotify_artist_id: "aqua", updated_by_user: nil)
      end

      it "「アクア（雨宮天）」の名義は「アクア」に寄せる" do
        artist = character("アクア")

        expect(resolver.find(credits([ "aqua", "アクア（雨宮天）" ]))).to eq(artist)
      end

      it "2 件以上当たるときは寄せない" do
        character("アクア（雨宮天）")
        character("アクア（高橋李依）", on: sibling)

        expect_not_found(credits([ "aqua", "アクア" ]))
      end

      it "別の Spotify ID を持つキャラクターには寄せない" do
        character("アクア（雨宮天）", spotify_id: "other")

        expect_not_found(credits([ "aqua", "アクア" ]))
      end

      it "声優が食い違うキャラクターには寄せない" do
        character("アクア（雨宮天）")

        expect_not_found(credits([ "aqua", "アクア (CV: 高橋李依)" ]))
      end
    end
  end

  describe "複数人のトラック" do
    let(:duet) { credits([ "a", "雨宮天" ], [ "r", "高橋李依" ]) }

    it "無ければ、Spotify の並び順の名前を「、」でつないだ連名を作ってメンバーを結ぶ" do
      expect_not_found(duet)

      artist = resolver.resolve!(duet)

      expect(artist.reload).to have_attributes(name: "雨宮天、高橋李依", artist_type: "joint", spotify_artist_id: nil, created_by_user: user)
      expect(artist.credit_members.pluck(:name, :spotify_artist_id)).to contain_exactly([ "雨宮天", "a" ], [ "高橋李依", "r" ])
      expect(artist.credit_members.map(&:updated_by_user)).to all(be_nil)
    end

    it "顔ぶれが一致する連名を、名前や並び順が違っても使う" do
      existing = joint("めぐみんとアクア", [ person("高橋李依", "r"), person("雨宮天", "a") ])

      expect_resolved_to(existing, duet)
    end

    it "顔ぶれが一致する連名が複数あれば id の小さいものを使う" do
      members = [ person("雨宮天", "a"), person("高橋李依", "r") ]
      first = joint("甲と乙", members)
      joint("乙と甲", members)

      expect(resolver.find(duet)).to eq(first)
    end

    it "区切りや「CV:」の違う名前の連名を使う。設定済みのメンバーは変えない" do
      member = person("駆け出し冒険者")
      existing = joint("アクア（雨宮天）×めぐみん（高橋李依）", [ member ])
      track_artists = credits([ "aqua", "アクア (CV: 雨宮 天)" ], [ "meg", "めぐみん (CV: 高橋李依)" ])

      expect(resolver.find(track_artists)).to eq(existing)
      expect(resolver.resolve!(track_artists)).to eq(existing)

      expect(existing.reload.credit_members).to contain_exactly(member)
    end

    it "「MYTH & ROID feat. TK」に寄せて、未分解の連名を確定する" do
      existing = person("MYTH & ROID feat. TK")
      track_artists = credits([ "myth", "MYTH & ROID" ], [ "tk", "TK" ])

      expect { expect(resolver.find(track_artists)).to eq(existing) }.not_to change { counts }
      expect(resolver.resolve!(track_artists)).to eq(existing)

      expect(existing.reload).to be_joint
      expect(existing.credit_members.pluck(:spotify_artist_id)).to contain_exactly("myth", "tk")
    end

    it "Spotify 側が別名義（Eir Aoi）でも、既存のアーティスト名を含む未分解の連名に寄せる" do
      eir = person("藍井エイル", "eir")
      existing = person("藍井エイル、春奈るな")
      track_artists = credits([ "eir", "Eir Aoi" ], [ "luna", "春奈るな" ])

      expect(resolver.find(track_artists)).to eq(existing)
      expect(resolver.resolve!(track_artists)).to eq(existing)

      expect(existing.reload).to be_joint
      expect(existing.credit_members).to include(eir)
      expect(existing.credit_members.size).to eq(2)
    end

    it "同じ取り込みの 2 曲目では、作った連名もメンバーも増えない" do
      first = resolver.resolve!(duet)

      expect { expect(resolver.resolve!(duet)).to eq(first) }.not_to change { counts }
      expect(resolver.find(duet)).to eq(first)
    end

    it "同じ取り込みで確定した未分解の連名を、次も使う" do
      existing = person("雨宮天、高橋李依")
      resolver.resolve!(duet)

      expect { expect(resolver.resolve!(duet)).to eq(existing) }.not_to change { counts }
    end

    it "重複を除くと 1 人になれば、連名にせずその人を使う" do
      artist = person("雨宮天", "a")

      expect_resolved_to(artist, credits([ "a", "雨宮天" ], [ "a", "雨宮天" ]))
    end
  end
end
