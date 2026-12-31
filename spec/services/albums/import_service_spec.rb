require "rails_helper"

RSpec.describe Albums::ImportService do
  include ActiveJob::TestHelper

  let(:client) { instance_double(Spotify::Client) }
  let(:user) { create(:user, :admin) }
  let(:series) { create(:anime_series) }
  let(:anime) { create(:anime, anime_series: series) }
  let(:sibling) { create(:anime, anime_series: series) }
  let(:other_anime) { create(:anime, anime_series: create(:anime_series)) }

  # artists は [ spotify_artist_id, 名前 ] の並び
  def track(id, title, *artists)
    artists = [ [ "sp-comp", "作曲家A" ] ] if artists.empty?
    { "id" => id, "name" => title, "artists" => artists.map { |artist_id, name| { "id" => artist_id, "name" => name } } }
  end

  def stub_album(tracks, id: "al1", name: "アルバムA", next_url: nil)
    allow(client).to receive(:get_album).with(id).and_return(
      "id" => id, "name" => name, "release_date" => "2024-01-02",
      "images" => [ { "url" => "https://example.com/large.jpg" }, { "url" => "https://example.com/small.jpg" } ],
      "tracks" => { "items" => tracks, "next" => next_url }
    )
  end

  def import(tracks = nil, id: "al1", target: anime, to_series: false, song_type: "soundtrack")
    stub_album(tracks, id: id) if tracks
    described_class.call(spotify_album_id: id, anime: target, to_series: to_series, song_type: song_type, user: user, client: client)
  end

  def song_of(title, artist, on: anime, song_type: :op, **attributes)
    song = create(:song, title: title, artist: artist, **attributes)
    create(:anime_song, anime: on, song: song, song_type: song_type) if on
    song
  end

  def person(name, spotify_id = nil) = create(:artist, name: name, spotify_artist_id: spotify_id)

  def character(name, on: anime, spotify_id: nil)
    create(:artist, name: name, artist_type: :character, anime: on, spotify_artist_id: spotify_id)
  end

  def voice_of(voice, chara) = ArtistRelation.create!(from_artist: voice, to_artist: chara, relation_type: :voice_of)

  def linked_track_id(song) = song.reload.spotify_link&.platform_track_id

  def song_by_track(track_id) = PlatformLink.spotify.find_by!(platform_track_id: track_id).song

  def record_counts
    [ Song, Album, AnimeSong, SeriesSong, PlatformLink, Artist, ArtistRelation ].to_h { |model| [ model.name, model.count ] }
  end

  describe "新しい曲の登録" do
    let(:tracks) do
      [ track("t1", "メインテーマ"), track("t2", "主題歌 (off vocal)"), track("t3", "主題歌 TV size") ]
    end

    it "off vocal や TV size も含め、全トラックを曲にしてリンク・アルバム・紐付け・種別を付ける" do
      result = import(tracks)

      expect(result).to have_attributes(created_count: 3, existing_count: 0)
      expect(result.failures).to be_empty
      expect(result.album).to eq(Album.find_by!(spotify_album_id: "al1"))
      expect(result.album).to have_attributes(name: "アルバムA", image_url: "https://example.com/large.jpg", release_date: "2024-01-02")
      songs = Song.order(:id).to_a
      expect(songs.map(&:title)).to eq([ "メインテーマ", "主題歌 (off vocal)", "主題歌 TV size" ])
      expect(songs.map { |song| linked_track_id(song) }).to eq(%w[t1 t2 t3])
      expect(songs.map(&:album)).to all(eq(result.album))
      expect(anime.anime_songs.pluck(:song_id, :song_type)).to match_array(songs.map { |song| [ song.id, "soundtrack" ] })
      expect(SeriesSong.count).to eq(0)
    end

    it "実行者が作成し、人が編集した曲として記録する" do
      import([ track("t1", "メインテーマ") ])

      song = Song.sole
      expect(song).to have_attributes(created_by_user: user, updated_by_user: user)
      expect(song).to be_edited_by_human
    end

    it "帰属先がシリーズ共通なら series_songs に指定の種別で入る" do
      import([ track("t1", "メインテーマ") ], to_series: true, song_type: "image")

      expect(series.series_songs.pluck(:song_id, :song_type)).to eq([ [ Song.sole.id, "image" ] ])
      expect(AnimeSong.count).to eq(0)
    end

    it "50 曲を超えるアルバムは、次のページがなくなるまで取得して全トラックを登録する" do
      tracks = (1..120).map { |i| track("t#{i}", "曲#{i}") }
      stub_album(tracks[0, 50], next_url: "https://api.spotify.com/v1/albums/al1/tracks?offset=50")
      expect(client).to receive(:album_tracks).with("al1", offset: 50).once
        .and_return("items" => tracks[50, 50], "next" => "https://api.spotify.com/v1/albums/al1/tracks?offset=100")
      expect(client).to receive(:album_tracks).with("al1", offset: 100).once
        .and_return("items" => tracks[100, 20], "next" => nil)

      result = import

      expect(result.created_count).to eq(120)
      expect(Song.order(:id).pluck(:title)).to eq((1..120).map { |i| "曲#{i}" })
    end

    it "「曲A」と「曲A - TV size」は別の曲になる" do
      existing = song_of("曲A", person("藍井エイル", "eir"))

      result = import([ track("t1", "曲A - TV size", [ "eir", "藍井エイル" ]) ])

      expect(result).to have_attributes(created_count: 1, existing_count: 0)
      expect(Song.pluck(:title)).to contain_exactly("曲A", "曲A - TV size")
      expect(linked_track_id(existing)).to be_nil
    end
  end

  describe "トラック ID が一致する曲" do
    it "名義や曲名が違っても使い、曲名・名義・リンク・アルバム・種別を変えず、アーティストも作らない" do
      album = Album.create!(spotify_album_id: "old", name: "元のアルバム")
      artist = person("ユイ（LiSA）")
      existing = song_of("旧題", artist, album: album, song_type: :ed)
      create(:platform_link, song: existing, platform_track_id: "t1")

      expect { @result = import([ track("t1", "新題", [ "sp-x", "別の名義" ]) ]) }
        .not_to change { [ Song.count, Artist.count, AnimeSong.count, SeriesSong.count, PlatformLink.count ] }

      expect(@result).to have_attributes(created_count: 0, existing_count: 1)
      expect(existing.reload).to have_attributes(title: "旧題", artist: artist, album: album, updated_by_user: nil)
      expect(linked_track_id(existing)).to eq("t1")
      expect(existing.anime_songs.pluck(:song_type)).to eq([ "ed" ])
    end

    it "アルバムが空の既存の曲にはアルバムを設定する" do
      existing = song_of("曲A", person("藍井エイル"))
      create(:platform_link, song: existing, platform_track_id: "t1")

      result = import([ track("t1", "曲A") ])

      expect(existing.reload.album).to eq(result.album)
    end

    it "シリーズの外の曲には指定した先への紐付けを足し、実行者が編集した曲にする" do
      artist = person("藍井エイル")
      existing = song_of("曲A", artist, on: other_anime, song_type: :op)
      create(:platform_link, song: existing, platform_track_id: "t1")

      result = import([ track("t1", "曲A") ], song_type: "insert")

      expect(result).to have_attributes(created_count: 0, existing_count: 1)
      expect(existing.reload).to have_attributes(title: "曲A", artist: artist, updated_by_user: user)
      expect(existing.anime_songs.pluck(:anime_id, :song_type)).to contain_exactly([ other_anime.id, "op" ], [ anime.id, "insert" ])
    end

    it "帰属先がシリーズ共通なら、シリーズの外の曲に series_songs を足す" do
      existing = song_of("曲A", person("藍井エイル"), on: other_anime, song_type: :op)
      create(:platform_link, song: existing, platform_track_id: "t1")

      result = import([ track("t1", "曲A") ], to_series: true, song_type: "image")

      expect(result).to have_attributes(created_count: 0, existing_count: 1)
      expect(existing.series_songs.pluck(:anime_series_id, :song_type)).to eq([ [ series.id, "image" ] ])
      expect(existing.anime_songs.pluck(:anime_id, :song_type)).to eq([ [ other_anime.id, "op" ] ])
      expect(existing.reload.updated_by_user).to eq(user)
    end

    it "同じシリーズの曲には紐付けを足さず、updated_by_user も変えない" do
      existing = song_of("曲A", person("藍井エイル"), on: sibling)
      create(:platform_link, song: existing, platform_track_id: "t1")

      expect { import([ track("t1", "曲A") ], to_series: true) }.not_to change { [ AnimeSong.count, SeriesSong.count ] }

      expect(existing.reload.updated_by_user).to be_nil
    end

    context "同じトラック ID の曲が複数ある" do
      def linked(title, on:)
        song_of(title, person("歌手#{title}#{on.id}"), on: on).tap { |song| create(:platform_link, song: song, platform_track_id: "t1") }
      end

      it "同じシリーズの曲を、曲名が同じ曲より優先する" do
        linked("曲A", on: other_anime)
        same_series = linked("別題", on: sibling)

        expect { import([ track("t1", "曲A") ]) }.not_to change { [ Song.count, AnimeSong.count ] }

        expect(same_series.reload.album).to be_present
        expect(Song.where.not(album_id: nil)).to contain_exactly(same_series)
      end

      it "シリーズの条件が同じなら、曲名が同じ曲を選ぶ" do
        linked("別題", on: sibling)
        same_title = linked("曲A", on: sibling)

        import([ track("t1", "曲A") ])

        expect(Song.where.not(album_id: nil)).to contain_exactly(same_title)
      end

      it "どれも同じ条件なら id の小さい曲を選ぶ" do
        first = linked("曲A", on: sibling)
        linked("曲A", on: anime)

        import([ track("t1", "曲A") ])

        expect(Song.where.not(album_id: nil)).to contain_exactly(first)
      end
    end
  end

  describe "曲名とアーティストが同じ曲" do
    it "正規化した曲名で比べ、未連携ならリンクとアルバムを付けて照合失敗の記録を消す。紐付けは足さない" do
      existing = song_of("Ｓｏｎｇ Ａ", person("藍井エイル", "eir"), on: sibling)
      create(:platform_link_attempt, song: existing)

      expect { @result = import([ track("t1", "song a", [ "eir", "藍井エイル" ]) ]) }
        .not_to change { [ Song.count, AnimeSong.count, SeriesSong.count ] }

      expect(@result).to have_attributes(created_count: 0, existing_count: 1)
      expect(linked_track_id(existing)).to eq("t1")
      expect(existing.reload).to have_attributes(title: "Ｓｏｎｇ Ａ", album: @result.album, updated_by_user: nil)
      expect(existing.platform_link_attempts).to be_empty
    end

    it "別のトラックに連携済みでも使い、リンクは変えない" do
      existing = song_of("曲A", person("藍井エイル", "eir"))
      create(:platform_link, song: existing, platform_track_id: "single-track")

      result = import([ track("t1", "曲A", [ "eir", "藍井エイル" ]) ])

      expect(result).to have_attributes(created_count: 0, existing_count: 1)
      expect(linked_track_id(existing)).to eq("single-track")
      expect(existing.reload.album).to eq(result.album)
    end

    it "リンクの無い曲に既にアルバムがあれば、リンクだけ付けてアルバムは変えない" do
      album = Album.create!(spotify_album_id: "old", name: "元のアルバム")
      existing = song_of("曲A", person("藍井エイル", "eir"), album: album)

      import([ track("t1", "曲A", [ "eir", "藍井エイル" ]) ])

      expect(linked_track_id(existing)).to eq("t1")
      expect(existing.reload.album).to eq(album)
    end

    it "別の作品にしか無い同名の曲は使わず、新しい曲を作る" do
      existing = song_of("曲A", person("藍井エイル", "eir"), on: other_anime)

      result = import([ track("t1", "曲A", [ "eir", "藍井エイル" ]) ])

      expect(result).to have_attributes(created_count: 1, existing_count: 0)
      expect(linked_track_id(existing)).to be_nil
      expect(existing.anime_songs.pluck(:anime_id)).to eq([ other_anime.id ])
    end

    it "シリーズの無い作品では、その作品の曲を使う" do
      solo = create(:anime)
      existing = song_of("曲A", person("藍井エイル", "eir"), on: solo)

      result = import([ track("t1", "曲A", [ "eir", "藍井エイル" ]) ], target: solo)

      expect(result).to have_attributes(created_count: 0, existing_count: 1)
      expect(linked_track_id(existing)).to eq("t1")
    end

    it "シリーズ共通の曲も同じシリーズの曲として使う" do
      existing = song_of("曲A", person("藍井エイル", "eir"), on: nil)
      create(:series_song, anime_series: series, song: existing)

      expect { import([ track("t1", "曲A", [ "eir", "藍井エイル" ]) ]) }
        .not_to change { [ Song.count, AnimeSong.count, SeriesSong.count ] }
    end

    it "同じシリーズのサントラを別のアルバムから取り込んでも、同じ曲は増えない" do
      import([ track("t1", "曲A") ])

      expect { import([ track("t2", "曲A") ], id: "al2", target: sibling) }
        .not_to change { [ Song.count, Artist.count, PlatformLink.count, AnimeSong.count ] }

      expect(linked_track_id(Song.sole)).to eq("t1")
      expect(Song.sole.album.spotify_album_id).to eq("al1")
    end
  end

  describe "同名のトラック" do
    let(:tracks) { [ track("t1", "曲A"), track("t2", "曲A") ] }

    it "曲名もアーティストも同じトラックは別々の曲になり、2 回目も増えない" do
      expect(import(tracks).created_count).to eq(2)
      expect(Song.count).to eq(2)
      expect(Artist.count).to eq(1)

      expect { @second = import(tracks) }.not_to change { record_counts }
      expect(@second).to have_attributes(created_count: 0, existing_count: 2)
    end

    it "既存の曲が 1 つあれば 1 トラックだけに割り当て、残りを新しい曲にする。2 回目も増えない" do
      existing = song_of("曲A", person("作曲家A", "sp-comp"))

      expect(import(tracks)).to have_attributes(created_count: 1, existing_count: 1)
      expect([ linked_track_id(existing), Song.where.not(id: existing.id).sole.spotify_link.platform_track_id ])
        .to contain_exactly("t1", "t2")

      expect { import(tracks) }.not_to change { record_counts }
    end

    it "名義まで一致するトラックを先に割り当てる" do
      existing = song_of("曲A", character("ユイ（LiSA）"))

      result = import([ track("t1", "曲A", [ "lisa", "LiSA" ]), track("t2", "曲A", [ "yui", "ユイ (CV: LiSA)" ]) ])

      expect(result).to have_attributes(created_count: 1, existing_count: 1)
      expect(linked_track_id(existing)).to eq("t2")
      created = song_by_track("t1")
      expect(created).not_to eq(existing)
      expect(created.artist.name).to eq("LiSA")
    end
  end

  describe "声優とキャラクターの突き合わせ" do
    def expect_reused(existing, *tracks_artists)
      result = import([ track("t1", "曲A", *tracks_artists) ])

      expect(result).to have_attributes(created_count: 0, existing_count: 1)
      expect(linked_track_id(existing)).to eq("t1")
      expect(Song.count).to eq(1)
    end

    def expect_new(existing, *tracks_artists)
      result = import([ track("t1", "曲A", *tracks_artists) ])

      expect(result).to have_attributes(created_count: 1, existing_count: 0)
      expect(linked_track_id(existing)).to be_nil
    end

    context "曲がキャラクター名義で、トラックが声優名義" do
      it "名前のかっこの中の声優と一致すれば使う" do
        existing = song_of("曲A", character("ユイ（LiSA）"))

        expect_reused(existing, [ "lisa", "LiSA" ])
        expect(existing.reload.artist.name).to eq("ユイ（LiSA）")
      end

      it "voice_of の声優と Spotify ID が一致すれば使う" do
        chara = character("ユイ")
        voice_of(person("LiSA", "lisa"), chara)
        existing = song_of("曲A", chara)

        expect_reused(existing, [ "lisa", "LiSA (リサ)" ])
      end

      it "声優でない名義のトラックには使わない" do
        existing = song_of("曲A", character("ユイ（LiSA）"))

        expect_new(existing, [ "eir", "藍井エイル" ])
      end

      it "別のシリーズの曲は使わない" do
        existing = song_of("曲A", character("ユイ（LiSA）", on: other_anime), on: other_anime)

        expect_new(existing, [ "lisa", "LiSA" ])
      end

      it "複数人のトラックでは使わない" do
        existing = song_of("曲A", character("ユイ（LiSA）"))

        expect_new(existing, [ "lisa", "LiSA" ], [ "eir", "藍井エイル" ])
      end
    end

    it "曲が未分解の連名の名義なら、メンバー 1 人のトラックには使わない" do
      existing = song_of("曲A", person("アクア（雨宮天）、めぐみん（高橋李依）"))

      expect_new(existing, [ "r", "高橋李依" ])
    end

    context "曲が声優名義で、トラックがキャラクター名義" do
      it "トラックの名義のかっこの中の声優と一致すれば使う" do
        existing = song_of("曲A", person("雨宮天"))

        expect_reused(existing, [ "aqua", "アクア (CV: 雨宮 天)" ])
      end

      it "かっこが無くても、voice_of だけで結ばれていれば使う" do
        voice = person("雨宮天")
        voice_of(voice, character("アクア"))
        existing = song_of("曲A", voice)

        expect_reused(existing, [ "aqua", "アクア" ])
      end

      it "声優が違えば使わない" do
        existing = song_of("曲A", person("高橋李依"))

        expect_new(existing, [ "aqua", "アクア (CV: 雨宮 天)" ])
      end
    end

    context "同じキャラクターの表記違い" do
      it "「アクア（雨宮天）」の曲を「アクア」のトラックに使う（取り込みのままの person でも）" do
        existing = song_of("曲A", person("アクア（雨宮天）"))

        expect_reused(existing, [ "aqua", "アクア" ])
      end

      it "逆に「アクア」の曲を「アクア（雨宮天）」のトラックに使う" do
        existing = song_of("曲A", person("アクア"))

        expect_reused(existing, [ "aqua", "アクア（雨宮天）" ])
      end

      it "声優が食い違えば使わない" do
        existing = song_of("曲A", person("アクア（雨宮天）"))

        expect_new(existing, [ "aqua", "アクア (CV: 高橋李依)" ])
      end

      it "曲のアーティストが別の Spotify ID を持てば使わない" do
        existing = song_of("曲A", person("アクア（雨宮天）", "other-aqua"))

        expect_new(existing, [ "aqua", "アクア" ])
      end
    end
  end

  describe "複数のアーティストのトラック" do
    let(:duet) { [ [ "a", "雨宮天" ], [ "r", "高橋李依" ] ] }

    it "連名の曲にして、各アーティストを credited_in で結ぶ。同じ顔ぶれは使い回す" do
      import([ track("t1", "曲A", *duet), track("t2", "曲B", *duet.reverse) ])

      joint = Artist.joint.sole
      expect(Song.pluck(:artist_id)).to eq([ joint.id, joint.id ])
      expect(joint.credit_members.pluck(:spotify_artist_id)).to contain_exactly("a", "r")
      expect(Artist.count).to eq(3)
    end

    it "確定した連名の未連携の曲の照合は、取り込みのコミット後に積む" do
      joint = create(:artist, name: "雨宮天、高橋李依")
      waiting = song_of("別の曲", joint, on: other_anime)
      depths = []
      allow(SpotifyTrackResolveJob.queue_adapter).to receive(:enqueue).and_wrap_original do |original, job|
        depths << ActiveRecord::Base.connection.open_transactions
        original.call(job)
      end
      outside = ActiveRecord::Base.connection.open_transactions

      import([ track("t1", "曲A", *duet) ])

      expect(joint.reload).to be_joint
      expect(enqueued_jobs.map { |job| job["arguments"] }).to include([ waiting.id ])
      expect(depths).to be_present.and all(eq(outside))
    end
  end

  it "いろいろなトラックのアルバムを 2 回取り込んでも、何も増えない" do
    song_of("既存の曲", character("ユイ（LiSA）"))
    tracks = [
      track("t1", "既存の曲", [ "lisa", "LiSA" ]),
      track("t2", "デュエット", [ "a", "雨宮天" ], [ "r", "高橋李依" ]),
      track("t3", "ソロ", [ "aqua", "アクア (CV: 雨宮 天)" ]),
      track("t4", "BGM"),
      track("t5", "BGM")
    ]
    import(tracks)

    expect { @second = import(tracks) }.not_to change { record_counts }
    expect(@second).to have_attributes(created_count: 0, existing_count: 5)
  end

  describe "失敗" do
    # 曲名が空のトラックは保存できない
    let(:broken) { track("bad", "", [ "x", "失敗する人" ]) }

    it "1 トラックが保存できなくても残りを取り込み、曲名と理由を返す" do
      result = import([ track("t1", "曲A"), broken, track("t2", "曲B") ])

      expect(result).to have_attributes(created_count: 2, existing_count: 0)
      expect(result.failures.size).to eq(1)
      expect(result.failures.first.title).to eq("")
      expect(result.failures.first.reason).to be_present
      expect(Song.pluck(:title)).to contain_exactly("曲A", "曲B")
      expect(PlatformLink.pluck(:platform_track_id)).to contain_exactly("t1", "t2")
    end

    it "失敗したトラックで作ったアーティストや連名は残らない" do
      import([ track("bad", "", [ "x", "失敗する人" ], [ "y", "失敗する相方" ]), track("t1", "曲A") ])

      expect(Artist.pluck(:name)).to eq([ "作曲家A" ])
      expect(ArtistRelation.count).to eq(0)
    end

    it "巻き戻したトラックのアーティストと連名を、次のトラックで使い回さない" do
      duet = [ [ "a", "雨宮天" ], [ "r", "高橋李依" ] ]

      result = import([ track("bad", "", *duet), track("t1", "曲A", *duet) ])

      expect(result).to have_attributes(created_count: 1)
      expect(result.failures.size).to eq(1)
      joint = Song.sole.artist
      expect(joint).to be_joint
      expect(joint.credit_members.pluck(:name)).to contain_exactly("雨宮天", "高橋李依")
      expect(Artist.count).to eq(3)
    end

    it "連名を確定できないトラックだけが失敗になり、残りは取り込む" do
      # 未分解の連名がメンバー 1 人の Spotify ID を誤って持っていて、メンバーが 2 人に満たない
      mislinked = person("雨宮天、高橋李依", "a")

      result = import([ track("t1", "曲A"), track("bad", "デュエット", [ "a", "雨宮天" ], [ "r", "高橋李依" ]), track("t2", "曲B") ])

      expect(result).to have_attributes(created_count: 2, existing_count: 0)
      expect(result.failures.map(&:title)).to eq([ "デュエット" ])
      expect(result.failures.first.reason).to be_present
      expect(Song.pluck(:title)).to contain_exactly("曲A", "曲B")
      expect(Artist.pluck(:name)).to contain_exactly("雨宮天、高橋李依", "作曲家A")
      expect(mislinked.reload).to have_attributes(artist_type: "person", spotify_artist_id: "a")
      expect(ArtistRelation.count).to eq(0)
    end

    it "API のエラーはそのまま上げ、何も保存しない" do
      stub_album([ track("t1", "曲A") ], next_url: "https://api.spotify.com/v1/albums/al1/tracks?offset=50")
      allow(client).to receive(:album_tracks).and_raise(Spotify::Client::Error, "HTTP 500")

      expect { import }.to raise_error(Spotify::Client::Error)
      expect([ Song.count, Album.count, Artist.count ]).to eq([ 0, 0, 0 ])
    end
  end
end
