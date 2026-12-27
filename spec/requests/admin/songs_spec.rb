require 'rails_helper'

RSpec.describe "管理画面の曲の登録・更新", type: :request do
  let(:user) { create(:user, :admin) }
  let(:artist) { create(:artist) }
  let(:song) { create(:song, title: "元の曲名", artist: artist) }

  let(:anime_a) { create(:anime, title: "紐づけアニメA") }
  let(:anime_b) { create(:anime, title: "紐づけアニメB") }
  let(:anime_c) { create(:anime, title: "紐づけアニメC") }
  let(:series_a) { create(:anime_series, name: "紐づけシリーズA") }
  let(:series_b) { create(:anime_series, name: "紐づけシリーズB") }
  let(:series_c) { create(:anime_series, name: "紐づけシリーズC") }

  before { sign_in user }

  # 画面のフォームは添字付きの名前（song[anime_entries][0][anime_id]）で送るので、配列ではなく Hash で送る
  def form_entries(key, *pairs)
    pairs.each_with_index.to_h { |(record, type), i| [ i.to_s, { key => record.id.to_s, song_type: type } ] }
  end

  def anime_entries(*pairs) = form_entries(:anime_id, *pairs)
  def series_entries(*pairs) = form_entries(:anime_series_id, *pairs)

  def create_song(**attributes)
    post admin_songs_path, params: { song: { title: "新しい曲", artist_id: artist.id.to_s, **attributes } }
  end

  def update_song(**attributes)
    patch admin_song_path(song), params: { song: { title: "元の曲名", artist_id: artist.id.to_s, **attributes } }
  end

  def anime_links(record) = record.anime_songs.reload.map { |link| [ link.anime_id, link.song_type ] }
  def series_links(record) = record.series_songs.reload.map { |link| [ link.anime_series_id, link.song_type ] }

  # フォームに選択済みとして埋め込まれた紐づけ。属性内の JSON はエスケープされるので、戻してから読む
  def selected_in_form(name_key)
    CGI.unescapeHTML(response.body).scan(/\{[^{}]*\}/).filter_map do |fragment|
      entry = JSON.parse(fragment)
      [ entry["id"], entry[name_key], entry["song_type"] ] if entry.key?(name_key) && entry.key?("song_type")
    rescue JSON::ParserError
      nil
    end
  end

  def selected_animes = selected_in_form("title")
  def selected_series = selected_in_form("name")

  def link_saved_entries
    create(:anime_song, song: song, anime: anime_a, song_type: :op)
    create(:anime_song, song: song, anime: anime_c, song_type: :ed)
    create(:series_song, song: song, anime_series: series_a, song_type: :op)
    create(:series_song, song: song, anime_series: series_c, song_type: :ed)
  end

  def expect_saved_entries_unchanged
    expect(anime_links(song)).to contain_exactly([ anime_a.id, "op" ], [ anime_c.id, "ed" ])
    expect(series_links(song)).to contain_exactly([ series_a.id, "op" ], [ series_c.id, "ed" ])
  end

  describe "アーティストが無い・存在しないとき" do
    {
      "パラメータが無い" => {},
      "空文字" => { artist_id: "" },
      "存在しない ID" => { artist_id: "0" }
    }.each do |label, artist_params|
      it "登録は 422 でエラーを出し、曲を作らない（#{label}）" do
        expect {
          post admin_songs_path, params: { song: { title: "新しい曲", **artist_params } }
        }.not_to change(Song, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("アーティストを入力してください")
      end

      it "更新は 422 でエラーを出し、曲と紐づけを変えない（#{label}）" do
        link_saved_entries

        patch admin_song_path(song), params: {
          song: { title: "変えた曲名", anime_entries: anime_entries([ anime_b, "insert" ]), **artist_params }
        }

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("アーティストを入力してください")
        expect(song.reload).to have_attributes(title: "元の曲名", artist_id: artist.id)
        expect_saved_entries_unchanged
      end
    end
  end

  describe "紐づけの保存" do
    it "登録でアニメとシリーズを紐づけられる" do
      create_song(
        anime_entries: anime_entries([ anime_a, "ed" ], [ anime_b, "insert" ]),
        series_entries: series_entries([ series_a, "image" ])
      )

      expect(response).to redirect_to(all_admin_songs_path)
      created = Song.find_by!(title: "新しい曲")
      expect(anime_links(created)).to contain_exactly([ anime_a.id, "ed" ], [ anime_b.id, "insert" ])
      expect(series_links(created)).to contain_exactly([ series_a.id, "image" ])
    end

    it "更新でアニメとシリーズの追加・種別変更・削除ができる" do
      link_saved_entries

      update_song(
        anime_entries: anime_entries([ anime_a, "insert" ], [ anime_b, "image" ]),
        series_entries: series_entries([ series_a, "soundtrack" ], [ series_b, "other" ])
      )

      expect(response).to redirect_to(all_admin_songs_path)
      expect(anime_links(song)).to contain_exactly([ anime_a.id, "insert" ], [ anime_b.id, "image" ])
      expect(series_links(song)).to contain_exactly([ series_a.id, "soundtrack" ], [ series_b.id, "other" ])
    end

    it "紐づけをすべて外して保存すると全削除になる" do
      link_saved_entries

      # すべて外すと、フォームからは紐づけのパラメータ自体が届かない
      update_song

      expect(response).to redirect_to(all_admin_songs_path)
      expect(anime_links(song)).to be_empty
      expect(series_links(song)).to be_empty
    end
  end

  describe "編集画面" do
    it "保存済みの紐づけと種別を表示する" do
      link_saved_entries

      get edit_admin_song_path(song)

      expect(selected_animes).to contain_exactly(
        [ anime_a.id, "紐づけアニメA", "op" ], [ anime_c.id, "紐づけアニメC", "ed" ]
      )
      expect(selected_series).to contain_exactly(
        [ series_a.id, "紐づけシリーズA", "op" ], [ series_c.id, "紐づけシリーズC", "ed" ]
      )
    end
  end

  describe "保存に失敗した再表示" do
    it "登録で、選んだアニメ・シリーズと種別が残る" do
      expect {
        create_song(
          title: "",
          anime_entries: anime_entries([ anime_a, "ed" ], [ anime_b, "insert" ]),
          series_entries: series_entries([ series_a, "image" ])
        )
      }.not_to change { [ Song.count, AnimeSong.count, SeriesSong.count ] }

      expect(response).to have_http_status(:unprocessable_content)
      expect(selected_animes).to contain_exactly(
        [ anime_a.id, "紐づけアニメA", "ed" ], [ anime_b.id, "紐づけアニメB", "insert" ]
      )
      expect(selected_series).to contain_exactly([ series_a.id, "紐づけシリーズA", "image" ])
    end

    it "アーティストが無くて登録に失敗しても、選んだ紐づけが残る" do
      create_song(
        artist_id: "",
        anime_entries: anime_entries([ anime_a, "ed" ]),
        series_entries: series_entries([ series_a, "insert" ])
      )

      expect(response).to have_http_status(:unprocessable_content)
      expect(selected_animes).to contain_exactly([ anime_a.id, "紐づけアニメA", "ed" ])
      expect(selected_series).to contain_exactly([ series_a.id, "紐づけシリーズA", "insert" ])
    end

    it "更新で、保存済みの内容ではなく送った紐づけと種別を表示し、DB は変えない" do
      link_saved_entries

      update_song(
        title: "",
        anime_entries: anime_entries([ anime_a, "insert" ], [ anime_b, "image" ]),
        series_entries: series_entries([ series_a, "soundtrack" ], [ series_b, "other" ])
      )

      expect(response).to have_http_status(:unprocessable_content)
      expect(selected_animes).to contain_exactly(
        [ anime_a.id, "紐づけアニメA", "insert" ], [ anime_b.id, "紐づけアニメB", "image" ]
      )
      expect(selected_series).to contain_exactly(
        [ series_a.id, "紐づけシリーズA", "soundtrack" ], [ series_b.id, "紐づけシリーズB", "other" ]
      )
      expect(response.body).not_to include("紐づけアニメC", "紐づけシリーズC")
      expect(song.reload.title).to eq("元の曲名")
      expect_saved_entries_unchanged
    end

    it "紐づけをすべて外して失敗したときは空のまま表示し、DB は変えない" do
      link_saved_entries

      update_song(title: "")

      expect(response).to have_http_status(:unprocessable_content)
      expect(selected_animes).to be_empty
      expect(selected_series).to be_empty
      expect(response.body).not_to include("紐づけアニメA", "紐づけアニメC", "紐づけシリーズA", "紐づけシリーズC")
      expect_saved_entries_unchanged
    end

    it "存在しないアニメ・シリーズの ID は除いて表示する" do
      create_song(
        title: "",
        anime_entries: anime_entries([ anime_a, "ed" ]).merge("1" => { anime_id: "0", song_type: "op" }),
        series_entries: series_entries([ series_a, "op" ]).merge("1" => { anime_series_id: "0", song_type: "op" })
      )

      expect(response).to have_http_status(:unprocessable_content)
      expect(selected_animes).to contain_exactly([ anime_a.id, "紐づけアニメA", "ed" ])
      expect(selected_series).to contain_exactly([ series_a.id, "紐づけシリーズA", "op" ])
    end
  end
end
