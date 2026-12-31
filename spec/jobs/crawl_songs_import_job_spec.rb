require 'rails_helper'

RSpec.describe CrawlSongsImportJob do
  let!(:ai_bot) { create(:user, email: User::AI_USER_EMAIL, role: :ai) }
  let(:series) { create(:anime_series) }
  let!(:anime) { create(:anime, anime_series: series) }
  let(:crawl_request) { create(:crawl_request, :for_series, anime_series: series, status: :crawling) }
  let(:items) do
    [
      { "title" => "主題歌", "artist_name" => "歌手A", "song_type" => "op", "anime_id" => anime.id },
      { "title" => "共通曲", "artist_name" => "歌手B", "song_type" => "insert" }
    ]
  end

  before do
    client = instance_double(Spotify::Client, search_artist: [], search_track: [])
    allow(Spotify::Client).to receive(:new).and_return(client)
  end

  def counts = [ Song.count, Artist.count, AnimeSong.count, SeriesSong.count ]

  it "同じ内容を 2 回取り込んでも、曲と紐づけが増えない" do
    described_class.perform_now(crawl_request.id, items)
    expect(counts).to eq [ 2, 2, 1, 1 ]

    crawl_request.update!(status: :pending)
    described_class.perform_now(crawl_request.id, items)

    expect(counts).to eq [ 2, 2, 1, 1 ]
    expect(crawl_request.reload).to be_done
  end

  describe "直した紐づけがあるシリーズの再クロール" do
    let!(:season2) { create(:anime, anime_series: series) }
    let(:song) { create(:song, title: "主題歌", artist: create(:artist, name: "歌手A"), updated_by_user: ai_bot) }
    let(:admin) { create(:user, :admin) }

    before { create(:anime_song, anime: season2, song: song) }

    def import(anime_id) = described_class.perform_now(crawl_request.id, [ items.first.merge("anime_id" => anime_id) ])
    def linked_animes = song.reload.animes.to_a
    def decide(result, in_series: series)
      create(:attribution_decision, attribution_request: create(:attribution_request, anime_series: in_series), song: song, result: result)
    end

    # 1 期は、直した結果として曲が 1 つも無い場合も、ほかの曲がある場合もある
    [ true, false ].each do |other_song|
      context "元の作品に#{other_song ? "ほかの曲がある" : "曲が無い"}とき" do
        before { create(:anime_song, anime: anime) if other_song }

        it "付け替えた曲、今のままでよいとした曲、人が編集した曲を、元の作品に紐づけない" do
          %i[moved kept].each do |result|
            decision = decide(result)
            import(anime.id)
            expect(linked_animes).to eq([ season2 ]), result.to_s
            decision.destroy!
          end

          song.update!(updated_by_user: admin)
          import(anime.id)
          expect(linked_animes).to eq [ season2 ]
          expect(Song.where(title: "主題歌").count).to eq 1
          expect(crawl_request.reload).to be_done
        end
      end
    end

    it "直した曲でも、直した後に始まったシーズンには紐づける" do
      new_season = create(:anime, anime_series: series, season: "#{Date.current.year - 1}-winter")
      song.update!(updated_by_user: admin, updated_at: Date.new(Date.current.year - 1, 1, 15))

      import(new_season.id)

      expect(linked_animes).to contain_exactly(season2, new_season)
    end

    it "直していない曲と、別のシリーズで付け替えただけの曲には、今までどおり紐づけを足す" do
      decide(:moved, in_series: create(:anime_series))

      import(anime.id)

      expect(linked_animes).to contain_exactly(season2, anime)
    end

    it "作品に紐づいた曲を、シリーズ共通の曲として足さない" do
      import(nil)

      expect(linked_animes).to eq [ season2 ]
      expect(song.series_songs).to be_empty
    end

    it "人がシリーズ共通から外した曲を、シリーズ共通に戻さない" do
      song.anime_songs.destroy_all
      song.update!(updated_by_user: admin)

      import(nil)

      expect(song.reload.series_songs).to be_empty
    end
  end
end
