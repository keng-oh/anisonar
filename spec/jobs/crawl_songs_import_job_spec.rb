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
end
