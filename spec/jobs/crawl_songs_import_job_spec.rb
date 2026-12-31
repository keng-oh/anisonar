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
    let!(:new_season) { create(:anime, anime_series: series) }
    let(:song) { create(:song, title: "主題歌", artist: create(:artist, name: "歌手A"), updated_by_user: ai_bot) }

    before do
      create(:anime_song, anime: anime) # 1 期には、ほかの曲がもうある
      create(:anime_song, anime: season2, song: song)
    end

    def import(anime_id) = described_class.perform_now(crawl_request.id, [ items.first.merge("anime_id" => anime_id) ])
    def linked_animes = song.reload.animes.to_a

    it "付け替えた曲と人が編集した曲を、元の作品に戻さない" do
      decision = create(:attribution_decision, attribution_request: create(:attribution_request, anime_series: series),
                                               song: song, from_anime_id: anime.id, result: :moved)
      import(anime.id)
      expect(linked_animes).to eq [ season2 ]

      decision.destroy!
      song.update!(updated_by_user: create(:user, :admin))
      import(anime.id)
      expect(linked_animes).to eq [ season2 ]
      expect(Song.where(title: "主題歌").count).to eq 1
      expect(crawl_request.reload).to be_done
    end

    it "直した曲でも、まだ曲の無い新シーズンには紐づける" do
      song.update!(updated_by_user: create(:user, :admin))

      import(new_season.id)

      expect(linked_animes).to contain_exactly(season2, new_season)
    end

    it "直していない曲と、別のシリーズで付け替えただけの曲には、今までどおり紐づけを足す" do
      create(:attribution_decision, song: song, result: :moved)

      import(anime.id)

      expect(linked_animes).to contain_exactly(season2, anime)
    end

    it "作品に紐づいた曲を、シリーズ共通の曲として足さない" do
      import(nil)

      expect(linked_animes).to eq [ season2 ]
      expect(song.series_songs).to be_empty
    end
  end
end
