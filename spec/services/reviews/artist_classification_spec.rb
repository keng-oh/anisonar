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

    describe "関係の相手が、取り込みのままの個人のとき" do
      let(:artist) { create(:artist, name: "戸松遥", created_by_user: ai_bot, updated_by_user: ai_bot) }
      let(:unit_relation) { { relation_type: "member_of", role: "unit", name: "スフィア" } }
      let(:character_relation) { { relation_type: "voice_of", role: "character", name: "アスナ", anime_id: anime.id } }

      def imported(name, **) = create(:artist, name:, created_by_user: ai_bot, updated_by_user: ai_bot, **)
      def apply_person(*relations, **) = apply(artist_type: "person", anime_id: nil, relations:, **)

      it "所属ユニットなら、種別をユニットに直して結びつける" do
        sphere = imported("スフィア")

        outcome = apply_person(unit_relation)

        expect(outcome.result).to eq("applied")
        expect(artist.reload.units).to eq([ sphere ])
        expect(sphere.reload).to have_attributes(artist_type: "unit", anime: nil, classified_at: nil, updated_by_user: ai_bot)
        expect(outcome.applied_changes["artists_retyped"]).to eq([ { "id" => sphere.id, "name" => "スフィア", "artist_type" => %w[person unit] } ])
        expect(outcome.applied_changes["artists_created"]).to eq([])
      end

      it "演じた役なら、所属アニメの付いたキャラクターに直して結びつける" do
        asuna = imported("アスナ")

        outcome = apply_person(character_relation)

        expect(outcome.result).to eq("applied")
        expect(outcome.applied_changes["artists_retyped"]).to eq([ { "id" => asuna.id, "name" => "アスナ", "artist_type" => %w[person character] } ])
        expect(artist.reload.voiced_characters).to eq([ asuna ])
        expect(asuna.reload).to have_attributes(artist_type: "character", anime:, classified_at: nil)
      end

      it "キャラクターのメンバーなら、所属アニメの付いたキャラクターに直して結びつける" do
        ria = imported("リア")

        outcome = apply(artist_type: "unit", anime_id: nil,
                        relations: [ { relation_type: "member_of", role: "member", name: "リア", artist_type: "character", anime_id: anime.id } ])

        expect(outcome.result).to eq("applied")
        expect(artist.reload.unit_members).to eq([ ria ])
        expect(ria.reload).to have_attributes(artist_type: "character", anime:, classified_at: nil)
      end

      it "人が「この内容で適用」で直した相手も、その後の相手自身の見直しは自動で適用される" do
        sphere = imported("スフィア")
        proposal = proposal(artist_type: "person", anime_id: nil, relations: [ unit_relation ])

        expect(described_class.apply(task, proposal, user: create(:user, :admin), force: true).result).to eq("applied")
        expect(sphere.reload).to be_unit

        own_review = proposal(artist_type: "unit", anime_id: nil, relations: [])
        expect(described_class.apply(create(:review_task, target: sphere), own_review, user: ai_bot).result).to eq("unchanged")
        expect(sphere.reload.classified_at).to be_present
      end

      it "連名のメンバーとしての関係だけなら、取り込みのままとみなす" do
        sphere = imported("スフィア")
        ArtistRelation.create!(from_artist: sphere, to_artist: create(:artist, artist_type: :joint), relation_type: :credited_in)

        expect(apply_person(unit_relation).result).to eq("applied")
        expect(sphere.reload).to be_unit
      end

      it "種別の合う同名のアーティストがいれば、それを使い、個人のほうは変えない" do
        person = imported("スフィア")
        unit = create(:artist, name: "スフィア", artist_type: :unit)

        outcome = apply_person(unit_relation)

        expect(artist.reload.units).to eq([ unit ])
        expect(person.reload).to be_person
        expect(outcome.applied_changes["artists_retyped"]).to eq([])
      end

      it "要確認になるとき、先に直した相手の種別も元に戻す" do
        editor = create(:user, :admin)
        asuna = create(:artist, name: "アスナ", updated_by_user: ai_bot)
        create(:artist, name: "スフィア", updated_by_user: editor)

        expect(apply_person(character_relation, unit_relation).result).to eq("needs_review")
        expect(asuna.reload).to have_attributes(artist_type: "person", anime: nil, updated_by_user: ai_bot)
        expect(ArtistRelation.count).to eq(0)
      end

      it "見直す対象と同じ名前の相手を、自分自身に結びつけない" do
        expect(apply_person(unit_relation.merge(name: "戸松遥")).result).to eq("needs_review")
        expect(artist.reload).to be_person
      end

      {
        "調べ終えた個人" => ->(sphere) { sphere.update!(classified_at: Time.current) },
        "人が最後に編集した個人" => ->(sphere) { sphere.update!(updated_by_user: create(:user, :admin)) },
        "キャラクターを演じている個人" => ->(sphere) {
          ArtistRelation.create!(from_artist: sphere, to_artist: create(:artist, artist_type: :character, anime: create(:anime)), relation_type: :voice_of)
        },
        "ほかのユニットのメンバーの個人" => ->(sphere) {
          ArtistRelation.create!(from_artist: sphere, to_artist: create(:artist, artist_type: :unit), relation_type: :member_of)
        }
      }.each do |label, prepare|
        it "相手が#{label}なら、何も変えずに要確認にする" do
          sphere = imported("スフィア")
          instance_exec(sphere, &prepare)

          [ false, true ].each do |force|
            outcome = nil
            expect { outcome = apply_person(unit_relation, force:) }.not_to change(ArtistRelation, :count)

            expect(outcome.result).to eq("needs_review")
            expect(outcome.reason).to include("スフィア", "個人")
            expect(sphere.reload).to be_person
            expect(artist.reload.classified_at).to be_nil
          end
        end
      end

      it "ほかのユニットのメンバーの個人を、別の作品のキャラクターのメンバーとして結びつけない" do
        anna = imported("アンナ")
        ArtistRelation.create!(from_artist: anna, to_artist: create(:artist, artist_type: :unit), relation_type: :member_of)

        outcome = apply(artist_type: "unit", anime_id: nil,
                        relations: [ { relation_type: "member_of", role: "member", name: "アンナ", artist_type: "character", anime_id: anime.id } ])

        expect(outcome.result).to eq("needs_review")
        expect(anna.reload).to be_person
      end
    end

    describe "表記の違う同じキャラクター" do
      def character(name, anime: self.anime) = create(:artist, name:, artist_type: :character, anime:)

      def apply_member(name, force: false)
        apply(force:, artist_type: "unit", anime_id: nil,
              relations: [ { relation_type: "member_of", role: "member", name:, artist_type: "character", anime_id: anime.id } ])
      end

      def apply_voice_actor(name)
        apply(artist_type: "person", anime_id: nil, relations: [ { relation_type: "voice_of", role: "character", name:, anime_id: anime.id } ])
      end

      context "関係の相手" do
        let(:artist) { create(:artist, name: "声優B", created_by_user: ai_bot, updated_by_user: ai_bot) }

        it "ユニットのメンバーを、かっこ付きで登録済みのキャラクターに結びつける" do
          haruhi = character("涼宮ハルヒ（平野綾）")

          expect(apply_member("涼宮ハルヒ").result).to eq("applied")
          expect(artist.reload.unit_members).to eq([ haruhi ])
          expect(Artist.where(name: "涼宮ハルヒ")).to be_empty
        end

        it "取り込みのままの個人なら、種別を直して結びつける" do
          haruhi = create(:artist, name: "涼宮ハルヒ（平野綾）", updated_by_user: ai_bot)
          create(:anime_song, anime:, song: create(:song, artist: haruhi))

          outcome = apply_member("涼宮ハルヒ")

          expect(outcome.result).to eq("applied")
          expect(outcome.applied_changes["artists_retyped"].map { |change| change["id"] }).to eq([ haruhi.id ])
          expect(haruhi.reload).to have_attributes(artist_type: "character", anime:)
        end

        it "役を演じる声優が違うキャラクターには結びつけない" do
          other = character("甲（声優A）")

          expect(apply_voice_actor("甲").result).to eq("applied")
          expect(artist.reload.voiced_characters.sole).not_to eq(other)
        end

        it "候補が複数なら、何も変えずに要確認にする" do
          character("甲（声優A）")
          character("甲（声優C）")

          [ false, true ].each do |force|
            outcome = nil
            expect { outcome = apply_member("甲", force:) }.not_to change { [ Artist.count, ArtistRelation.count ] }
            expect(outcome.result).to eq("needs_review")
            expect(outcome.reason).to include("甲（声優A）", "甲（声優C）")
            expect(artist.reload).to have_attributes(artist_type: "person", classified_at: nil)
          end
        end

        it "すでに結びついた相手がいれば、重複があっても要確認にしない" do
          linked = character("甲（声優A）")
          character("甲（声優C）")
          artist.update!(artist_type: :unit)
          ArtistRelation.create!(from_artist: linked, to_artist: artist, relation_type: :member_of)

          expect(apply_member("甲").result).to eq("unchanged")
          expect(artist.reload.unit_members).to eq([ linked ])
        end
      end

      context "見直す対象自身" do
        it "声優名の無い同じキャラクターがいれば、「この内容で適用」でも要確認にする" do
          other = character("アクア")

          [ false, true ].each do |force|
            outcome = apply(force:)
            expect(outcome.result).to eq("needs_review")
            expect(outcome.reason).to include("アクア", "ID: #{other.id}")
            expect(artist.reload).to be_person
          end
        end

        it "声優違い（判定の声優も含む）や、別の作品のキャラクターなら止めない" do
          character("アクア（別の声優）")
          character("アクア", anime: create(:anime))
          expect(apply.result).to eq("applied")
        end

        it "名前に声優名が無くても、判定の声優が違えば止めない" do
          artist.update!(name: "アクア")
          character("アクア（別の声優）")
          expect(apply.result).to eq("applied")
        end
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
