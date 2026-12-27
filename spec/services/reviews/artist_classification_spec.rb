require 'rails_helper'

RSpec.describe Reviews::ArtistClassification do
  let!(:ai_bot) { create(:user, email: User::AI_USER_EMAIL, role: :ai) }
  let(:anime) { create(:anime, title: "このすば") }
  let(:artist) { create(:artist, name: "アクア（雨宮天）", created_by_user: ai_bot, updated_by_user: ai_bot) }
  let(:task) { create(:review_task, target: artist) }

  before { create(:anime_song, anime:, song: create(:song, artist:)) }

  def proposal(**attrs)
    {
      "artist_type" => "character", "anime_id" => anime.id,
      "relations" => [ { "relation_type" => "voice_of", "role" => "voice_actor", "name" => "雨宮天" } ],
      "confidence" => "high", "evidence" => "アクア（声 - 雨宮天）"
    }.merge(attrs.deep_stringify_keys)
  end

  def apply(force: false, **attrs) = described_class.apply(task, proposal(**attrs), user: ai_bot, force:)

  describe ".apply" do
    it "high で検証を通れば、種別・所属アニメ・関係が付いて applied になる" do
      outcome = apply

      expect(outcome.result).to eq("applied")
      artist.reload
      expect(artist).to be_character
      expect(artist.anime).to eq(anime)
      expect(artist.voice_actors.map(&:name)).to eq([ "雨宮天" ])
      expect(artist.classified_at).to be_present
      expect(artist.updated_by_user).to eq(ai_bot)
      expect(outcome.applied_changes["artist"]).to eq("artist_type" => %w[person character], "anime_id" => [ nil, anime.id ])
      expect(outcome.applied_changes["relations_added"]).to eq([ { "relation_type" => "voice_of", "from" => "雨宮天", "to" => "アクア（雨宮天）" } ])
    end

    it "関係の相手が未登録なら AI ボットの作成として作り、その相手にもタスクを積む" do
      apply

      voice_actor = Artist.find_by!(name: "雨宮天")
      expect(voice_actor).to be_person
      expect(voice_actor.created_by_user).to eq(ai_bot)
      expect(ReviewTask.pending.where(target: voice_actor, trigger: "import")).to exist
    end

    it "同じ正規化名の既存のアーティストがあればそれを使い、作らない" do
      existing = create(:artist, name: "雨宮 天")

      expect { apply }.not_to change(Artist, :count)
      expect(artist.reload.voice_actors).to eq([ existing ])
      expect(ReviewTask.where(target: existing)).not_to exist
    end

    it "ユニットとメンバーを結べる" do
      outcome = apply(artist_type: "unit", anime_id: nil,
                      relations: [ { relation_type: "member_of", role: "member", name: "南條愛乃", artist_type: "person" } ])

      expect(outcome.result).to eq("applied")
      expect(artist.reload).to be_unit
      expect(artist.unit_members.map(&:name)).to eq([ "南條愛乃" ])
    end

    describe "ユニットのメンバーの種別" do
      let(:artist) { create(:artist, name: "アクセルハーツ", created_by_user: ai_bot, updated_by_user: ai_bot) }

      def apply_member(force: false, **attrs)
        apply(force:, artist_type: "unit", anime_id: nil, relations: [ { relation_type: "member_of", role: "member", name: "リア", **attrs } ])
      end

      def apply_character(**) = apply_member(artist_type: "character", anime_id: anime.id, **)

      it "キャラクターなら、所属アニメの付いたキャラクターとして作り、見直しに積む" do
        expect(apply_character.result).to eq("applied")

        member = artist.reload.unit_members.sole
        expect(member).to have_attributes(name: "リア", artist_type: "character", anime:)
        expect(ReviewTask.pending.where(target: member)).to exist
      end

      it "個人なら、未登録なら個人として作る" do
        expect(apply_member(artist_type: "person").result).to eq("applied")
        expect(artist.reload.unit_members.sole).to have_attributes(name: "リア", artist_type: "person")
      end

      it "個人なら、同名のキャラクターがいても、調べ終えた同名の個人に結びつく" do
        create(:artist, name: "リア", artist_type: :character, anime: create(:anime))
        existing = create(:artist, name: "リア", classified_at: Time.current)

        expect(apply_member(artist_type: "person").result).to eq("applied")
        expect(artist.reload.unit_members).to eq([ existing ])
      end

      it "同じシリーズの同名のキャラクターがいれば、それに結びつく" do
        series = create(:anime_series)
        anime.update!(anime_series: series)
        existing = create(:artist, name: "リア", artist_type: :character, anime: create(:anime, anime_series: series))

        expect(apply_character.result).to eq("applied")
        expect(artist.reload.unit_members).to eq([ existing ])
      end

      it "別の作品の同名のキャラクターには結びつかず、新しく作る" do
        other = create(:artist, name: "リア", artist_type: :character, anime: create(:anime))

        expect(apply_character.result).to eq("applied")
        expect(artist.reload.unit_members.sole).not_to eq(other)
      end

      it "同名の、種別をまだ調べていない個人には、キャラクターの判定でも結びつく" do
        existing = create(:artist, name: "リア", classified_at: nil)

        expect(apply_character.result).to eq("applied")
        expect(artist.reload.unit_members).to eq([ existing ])
      end

      it "既に結びついているメンバーは、種別の判定が違っても要確認にしない" do
        existing = create(:artist, name: "リア", artist_type: :character, anime:)
        artist.update!(artist_type: :unit)
        ArtistRelation.create!(from_artist: existing, to_artist: artist, relation_type: :member_of)

        expect(apply_member(artist_type: "person").result).to eq("unchanged")
        expect(artist.reload.unit_members).to eq([ existing ])
      end

      shared_examples "何も変えずに要確認にする" do |*reasons|
        it do
          [ false, true ].each do |force|
            outcome = nil
            expect { outcome = member_outcome(force) }.not_to change { [ Artist.count, ArtistRelation.count, ReviewTask.where.not(target: artist).count ] }

            expect(outcome.result).to eq("needs_review")
            expect(outcome.reason).to include("リア", *reasons)
            expect(artist.reload).to have_attributes(artist_type: "person", classified_at: nil)
          end
        end
      end

      context "種別が判定に無い" do
        def member_outcome(force) = apply_member(force:)

        it_behaves_like "何も変えずに要確認にする", "種別"
      end

      context "種別が個人・キャラクター以外" do
        def member_outcome(force) = apply_member(force:, artist_type: "unit")

        it_behaves_like "何も変えずに要確認にする", "種別"
      end

      context "キャラクターなのに所属アニメが無い" do
        def member_outcome(force) = apply_member(force:, artist_type: "character")

        it_behaves_like "何も変えずに要確認にする", "所属アニメ"
      end

      context "キャラクターなのに所属アニメが無く、ユニット自身の anime_id だけがある" do
        def member_outcome(force)
          apply(force:, artist_type: "unit", anime_id: anime.id,
                relations: [ { relation_type: "member_of", role: "member", name: "リア", artist_type: "character" } ])
        end

        it_behaves_like "何も変えずに要確認にする", "所属アニメ"
      end

      context "キャラクターの所属アニメが候補に無い" do
        let!(:unrelated) { create(:anime) }

        def member_outcome(force) = apply_member(force:, artist_type: "character", anime_id: unrelated.id)

        it_behaves_like "何も変えずに要確認にする", "所属アニメ"
      end

      context "個人の判定で、同名のアーティストがキャラクターしかいない" do
        before { create(:artist, name: "リア", artist_type: :character, anime: create(:anime)) }

        def member_outcome(force) = apply_member(force:, artist_type: "person")

        it_behaves_like "何も変えずに要確認にする", "キャラクター"
      end

      context "キャラクターの判定で、同名のアーティストが調べ終えた個人しかいない" do
        before { create(:artist, name: "リア", classified_at: Time.current) }

        def member_outcome(force) = apply_character(force:)

        it_behaves_like "何も変えずに要確認にする", "個人"
      end

      it "要確認になるとき、先に処理したほかのメンバーも残さない" do
        create(:artist, name: "リア", classified_at: Time.current)
        member = { relation_type: "member_of", role: "member", artist_type: "character", anime_id: anime.id }

        outcome = apply(artist_type: "unit", anime_id: nil, relations: [ member.merge(name: "シエロ"), member.merge(name: "リア") ])

        expect(outcome.result).to eq("needs_review")
        expect(Artist.where(name: "シエロ")).not_to exist
        expect(ArtistRelation.count).to eq(0)
        expect(ReviewTask.count).to eq(1)
      end
    end

    it "判定が今と同じなら unchanged で、classified_at は入る" do
      outcome = apply(artist_type: "person", anime_id: nil, relations: [])

      expect(outcome.result).to eq("unchanged")
      expect(artist.reload.classified_at).to be_present
    end

    it "既存の関係は消さない" do
      other_unit = create(:artist, artist_type: :unit)
      ArtistRelation.create!(from_artist: artist, to_artist: other_unit, relation_type: :member_of)

      apply

      expect(artist.reload.units).to eq([ other_unit ])
    end

    context "自動で適用する条件を満たさないとき" do
      shared_examples "何も変えずに needs_review" do |reason|
        it do
          outcome = subject

          expect(outcome.result).to eq("needs_review")
          expect(outcome.reason).to include(reason)
          artist.reload
          expect(artist).to be_person
          expect(artist.classified_at).to be_nil
          expect(ArtistRelation.count).to eq(0)
          expect(Artist.where(name: "雨宮天")).not_to exist
        end
      end

      context("medium") { subject { apply(confidence: "medium") }; it_behaves_like "何も変えずに needs_review", "確度" }
      context("根拠が空") { subject { apply(evidence: "") }; it_behaves_like "何も変えずに needs_review", "根拠" }
      context("候補に無いアニメ") { subject { apply(anime_id: create(:anime).id) }; it_behaves_like "何も変えずに needs_review", "所属アニメ" }
      context("不正な種別") { subject { apply(artist_type: "joint") }; it_behaves_like "何も変えずに needs_review", "種別" }
      context("立場と合わない関係") do
        subject { apply(relations: [ { relation_type: "voice_of", role: "character", name: "雨宮天" } ]) }

        it_behaves_like "何も変えずに needs_review", "結べない"
      end
      context("人が最後に編集したアーティスト") do
        subject { apply }

        before { artist.update!(updated_by_user: create(:user, :admin)) }

        it_behaves_like "何も変えずに needs_review", "人が最後に編集"
      end
      context("既存の相手の種別が関係に合わない") do
        subject { apply }

        before { create(:artist, name: "雨宮天", artist_type: :unit) }

        it "変えずに needs_review" do
          outcome = subject

          expect(outcome.result).to eq("needs_review")
          expect(outcome.reason).to include("適用できない")
          expect(artist.reload).to be_person
          expect(ArtistRelation.count).to eq(0)
        end
      end
    end

    context "force: true" do
      it "medium・人が編集したアーティストでも適用する" do
        artist.update!(updated_by_user: create(:user, :admin))

        expect(apply(force: true, confidence: "medium").result).to eq("applied")
      end

      it "合わない関係は needs_review のまま" do
        outcome = apply(force: true, relations: [ { relation_type: "voice_of", role: "character", name: "雨宮天" } ])

        expect(outcome.result).to eq("needs_review")
      end
    end
  end

  describe ".payload" do
    it "アーティスト・曲・アニメの候補・関係が入る" do
      series = create(:anime_series)
      anime.update!(anime_series: series, wikipedia_url: "https://ja.wikipedia.org/wiki/x")
      sibling = create(:anime, anime_series: series)

      payload = described_class.payload(task)

      expect(payload[:artist]).to include(id: artist.id, name: "アクア（雨宮天）", artist_type: "person")
      expect(payload[:songs].first[:animes].first).to include(id: anime.id, song_type: "op", wikipedia_url: "https://ja.wikipedia.org/wiki/x")
      expect(payload[:candidate_animes].map { |a| a[:id] }).to contain_exactly(anime.id, sibling.id)
      expect(payload[:relations]).to eq([])
    end

    it "所属アニメの候補はシリーズごとにまとめ、その中を時系列で並べる。シリーズの無い作品は最後" do
      first_series, second_series = create_list(:anime_series, 2)
      anime.update!(season: "2020-winter")
      later = create(:anime, anime_series: second_series, season: "2021-winter")
      autumn = create(:anime, anime_series: first_series, season: "2025-autumn")
      winter = create(:anime, anime_series: first_series, season: "2025-winter")
      [ later, autumn ].each { |a| create(:anime_song, anime: a, song: create(:song, artist: artist)) }

      expect(described_class.payload(task)[:candidate_animes].map { |a| a[:id] }).to eq([ winter, autumn, later, anime ].map(&:id))
    end
  end

  describe ".bulk_targets" do
    it "未調査で連名でないアーティスト" do
      joint = create(:artist, artist_type: :joint)
      classified = create(:artist, classified_at: Time.current)

      expect(described_class.bulk_targets).to include(artist)
      expect(described_class.bulk_targets).not_to include(joint, classified)
    end
  end
end
